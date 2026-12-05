/* Black Book link-cable extension for the mGBA libretro core.
 * Included at the end of src/platform/libretro/libretro.c (so it is part of mGBA, MPL-2.0).
 *
 * Gives two cores on two phones a virtual link cable over any byte transport (Black Book uses Crew Link).
 *   - GB / GBC serial (SB/SC), GBA multiplayer (16-bit, 2 players) and GBA normal 8/32-bit mode.
 *   - Per-transfer lockstep: the clock owner (GB internal clock / GBA parent) waits for the other side's
 *     "armed" value, then sends its own. The other side completes its transfer when that arrives.
 *   - Frame lockstep with slack: neither side runs more than BBL_SLACK frames ahead of the other unless the
 *     other is blocked waiting for a transfer. Frames run during such a wait are absorbed (a per-side bias), so
 *     nobody has to fast-forward or freeze afterwards. Both games therefore slow down together on a slow link
 *     instead of timing out.
 * Only 16-byte link messages ever cross; nothing from the ROM or save is sent.
 */
#include <pthread.h>
#include <time.h>
#include <mgba/internal/gb/io.h>
#include <mgba/internal/gb/sio.h>
#include <mgba/internal/gba/io.h>
#include <mgba/internal/gba/sio.h>

#define BBL_SLACK 2
#define BBL_GONE_MS 2500  /* nothing heard for this long: treat the other phone as gone (no waiting, no lockstep) */
#define BBL_Q 512
enum { BBL_ARM = 1, BBL_XFER = 2, BBL_FRAME = 3, BBL_WAIT = 4, BBL_PING = 5, BBL_PONG = 6, BBL_BYE = 7 };
struct BBLMsg { uint8_t t, mode; uint16_t pad; uint32_t seq, v, frame; };
typedef void (*bblink_tx_fn)(const uint8_t* data, size_t len, void* user);

static struct {
	pthread_mutex_t mx; pthread_cond_t cv; int mxInit;
	struct BBLMsg q[BBL_Q]; int qh, qt;
	bblink_tx_fn tx; void* user;
	int role, active, platform;
	uint32_t frame, peerFrame; int peerWaiting, peerBye;
	int bias, peerBias; /* frames each side ran ahead while the other was blocked in transfers; absorbed, not caught up */
	uint32_t armSeq, armV; int armFresh, armMode;        /* latest value the other side armed */
	uint32_t mySeq, myV; int myArmed;           /* what we armed (when not the clock owner) */
	uint32_t pend[2]; uint32_t pendN;           /* finished values for mGBA's completion event */
	int rearmHold;
	int rtt; unsigned xfers, timeouts, msgsIn; long long lastIn;
	struct mTimingEvent poll;
	struct GBSIODriver gbd; struct GBASIODriver gbad;
} L;

static long long _bblMs(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (long long) t.tv_sec * 1000 + t.tv_nsec / 1000000; }
static int _bblMode(void) { /* 0 GB, 1 GBA multi, 2 GBA normal 8, 3 GBA normal 32 */
	if (L.platform != mPLATFORM_GBA) return 0;
	enum GBASIOMode m = ((struct GBA*) core->board)->sio.mode;
	return m == GBA_SIO_MULTI ? 1 : m == GBA_SIO_NORMAL_8 ? 2 : m == GBA_SIO_NORMAL_32 ? 3 : 4;
}
static void _bblSend(int t, uint32_t seq, uint32_t v) {
	if (!L.tx) return;
	uint8_t b[16]; struct BBLMsg m = { (uint8_t) t, (uint8_t) _bblMode(), 0, seq, v, L.frame };
	memcpy(b, &m, 16); L.tx(b, 16, L.user);
}
static int _bblGone(void) { return L.peerBye || _bblMs() - L.lastIn > BBL_GONE_MS; }
static int _bblTimeout(void) { int t = L.rtt ? 3 * L.rtt + 30 : 400; return t < 60 ? 60 : (t > 800 ? 800 : t); }

static void _bblApplyXfer(const struct BBLMsg* m);
/* Handle queued messages. Called on the emulation thread only. stopAtXfer: leave XFERs queued (used while
 * blocked inside an SIO callback, where completing another transfer isn't safe). Caller holds L.mx. */
static void _bblDrainLocked(int stopAtXfer) {
	while (L.qh != L.qt) {
		struct BBLMsg m = L.q[L.qh];
		if (m.t == BBL_XFER && stopAtXfer) return;
		L.qh = (L.qh + 1) % BBL_Q;
		switch (m.t) {
		case BBL_FRAME:
			if (L.peerWaiting) { int lead = (int) L.frame - (int) m.v; L.bias = lead > 0 ? lead : 0; } /* their wait ended: keep our lead */
			L.peerFrame = m.v; L.peerBias = (int) m.seq; L.peerWaiting = 0; break;
		case BBL_WAIT: L.peerWaiting = m.v; if (m.frame > L.peerFrame) L.peerFrame = m.frame; break;
		case BBL_ARM: L.armSeq = m.seq; L.armV = m.v; L.armMode = m.mode; L.armFresh = 1; break;
		case BBL_PING: _bblSend(BBL_PONG, 0, m.v); break;
		case BBL_PONG: { int r = (int) (_bblMs() - (long long) m.v); if (r >= 0 && r < 10000) L.rtt = L.rtt ? (L.rtt * 3 + r) / 4 : r; } break;
		case BBL_BYE: L.peerBye = 1; L.peerWaiting = 1; break;
		case BBL_XFER: pthread_mutex_unlock(&L.mx); _bblApplyXfer(&m); pthread_mutex_lock(&L.mx); break;
		}
	}
}
/* Clock owner: wait for the other side's armed value. Returns 1 if it came in time. */
static int _bblWaitArm(uint32_t* out) {
	pthread_mutex_lock(&L.mx);
	_bblDrainLocked(1);
	int want = _bblMode();
	if (L.armFresh && L.armMode != want) L.armFresh = 0; /* armed in another mode: stale */
	if (!L.armFresh && !_bblGone()) {
		_bblSend(BBL_WAIT, 0, 1);
		long long end = _bblMs() + _bblTimeout();
		while (!L.armFresh && !_bblGone()) {
			long long left = end - _bblMs(); if (left <= 0) break;
			struct timespec ts; clock_gettime(CLOCK_REALTIME, &ts);
			long long ns = ts.tv_nsec + (left < 5 ? left : 5) * 1000000LL; ts.tv_sec += ns / 1000000000LL; ts.tv_nsec = ns % 1000000000LL;
			pthread_cond_timedwait(&L.cv, &L.mx, &ts);
			_bblDrainLocked(1);
			if (L.armFresh && L.armMode != want) L.armFresh = 0;
		}
	}
	int ok = L.armFresh;
	if (ok) { *out = L.armV; L.armFresh = 0; L.xfers++; } else L.timeouts++;
	pthread_mutex_unlock(&L.mx);
	return ok;
}
static void _bblArm(uint32_t v) { L.myArmed = 1; L.myV = v; _bblSend(BBL_ARM, ++L.mySeq, v); }

/* ---- Game Boy / Game Boy Color ---- */
static struct GB* _bblGB(void) { return (struct GB*) core->board; }
static bool _bblGBInit(struct GBSIODriver* d) { UNUSED(d); return true; }
static void _bblGBDeinit(struct GBSIODriver* d) { UNUSED(d); }
static void _bblGBWriteSB(struct GBSIODriver* d, uint8_t v) {
	UNUSED(d);
	if (L.myArmed) _bblArm(v); /* value changed after arming: re-arm */
}
static uint8_t _bblGBWriteSC(struct GBSIODriver* d, uint8_t sc) {
	struct GB* gb = _bblGB();
	if (!GBRegisterSCIsEnable(sc)) { L.myArmed = 0; return sc; }
	if (GBRegisterSCIsShiftClock(sc)) { /* we own the clock */
		uint32_t peer = 0xFF;
		uint8_t mine = gb->memory.io[GB_REG_SB];
		uint32_t seq = L.armSeq;
		if (_bblWaitArm(&peer)) _bblSend(BBL_XFER, seq, mine);
		d->p->pendingSB = (uint8_t) peer;
	} else {
		_bblArm(gb->memory.io[GB_REG_SB]);
	}
	return sc;
}

/* ---- Game Boy Advance ---- */
static struct GBA* _bblGBA(void) { return (struct GBA*) core->board; }
static bool _bblGBAInit(struct GBASIODriver* d) { UNUSED(d); return true; }
static void _bblGBADeinit(struct GBASIODriver* d) { UNUSED(d); }
static void _bblGBAReset(struct GBASIODriver* d) { UNUSED(d); }
static void _bblGBASetMode(struct GBASIODriver* d, enum GBASIOMode m) { UNUSED(d); UNUSED(m); L.myArmed = 0; }
static bool _bblGBAHandles(struct GBASIODriver* d, enum GBASIOMode m) { UNUSED(d); return m == GBA_SIO_MULTI || m == GBA_SIO_NORMAL_8 || m == GBA_SIO_NORMAL_32; }
static int _bblGBAConnected(struct GBASIODriver* d) { UNUSED(d); return 1; }
static int _bblGBAId(struct GBASIODriver* d) { UNUSED(d); return L.role; }
static uint16_t _bblGBAWriteSIOCNT(struct GBASIODriver* d, uint16_t v) {
	if (d->p->mode == GBA_SIO_MULTI) return GBASIOMultiplayerFillReady(v);
	return GBASIONormalClearSi(v);
}
static uint16_t _bblGBAWriteRCNT(struct GBASIODriver* d, uint16_t v) { UNUSED(d); return v; }
static uint32_t _bblNormalData(struct GBA* g, enum GBASIOMode m) {
	return m == GBA_SIO_NORMAL_8 ? g->memory.io[GBA_REG(SIODATA8)] & 0xFF
		: (uint32_t) g->memory.io[GBA_REG(SIODATA32_LO)] | ((uint32_t) g->memory.io[GBA_REG(SIODATA32_HI)] << 16);
}
static bool _bblGBAStart(struct GBASIODriver* d) {
	struct GBA* g = _bblGBA();
	enum GBASIOMode m = d->p->mode;
	if (m == GBA_SIO_MULTI) { /* only the parent (id 0) gets here */
		uint32_t child = 0xFFFF, seq = L.armSeq;
		uint16_t mine = g->memory.io[GBA_REG(SIOMLT_SEND)];
		if (_bblWaitArm(&child)) _bblSend(BBL_XFER, seq, mine);
		L.pend[0] = mine; L.pend[1] = child & 0xFFFF;
		return true;
	}
	if (GBASIONormalIsSc(d->p->siocnt)) { /* bit 0: we drive the clock */
		uint32_t peer = 0xFFFFFFFF, seq = L.armSeq;
		uint32_t mine = _bblNormalData(g, m);
		if (_bblWaitArm(&peer)) _bblSend(BBL_XFER, seq, mine);
		L.pendN = peer;
		return true;
	}
	_bblArm(_bblNormalData(g, m));
	return false; /* completed when the clock owner's value arrives */
}
static void _bblGBAFinishMulti(struct GBASIODriver* d, uint16_t data[4]) { UNUSED(d); data[0] = L.pend[0]; data[1] = L.pend[1]; data[2] = data[3] = 0xFFFF; }
static uint8_t _bblGBAFinish8(struct GBASIODriver* d) { UNUSED(d); return L.pendN & 0xFF; }
static uint32_t _bblGBAFinish32(struct GBASIODriver* d) { UNUSED(d); return L.pendN; }

static void _bblApplyXfer(const struct BBLMsg* m) {
	if (m->mode != _bblMode()) return; /* the other side moved on to another mode */
	if (L.platform == mPLATFORM_GB) {
		struct GB* gb = _bblGB();
		uint8_t sc = gb->memory.io[GB_REG_SC];
		if (!GBRegisterSCIsEnable(sc) || GBRegisterSCIsShiftClock(sc)) return; /* not waiting as the other end */
		gb->memory.io[GB_REG_SB] = (uint8_t) m->v;
		gb->memory.io[GB_REG_SC] = GBRegisterSCClearEnable(sc);
		gb->memory.io[GB_REG_IF] |= (1 << GB_IRQ_SIO);
		GBUpdateIRQs(gb);
		L.myArmed = 0; L.xfers++;
		return;
	}
	struct GBA* g = _bblGBA();
	if (g->sio.mode == GBA_SIO_MULTI && L.role == 1) {
		uint16_t data[4] = { (uint16_t) m->v, (uint16_t) (L.myArmed ? L.myV : g->memory.io[GBA_REG(SIOMLT_SEND)]), 0xFFFF, 0xFFFF };
		GBASIOMultiplayerFinishTransfer(&g->sio, data, 0);
		L.myArmed = 0; L.rearmHold = 2; L.xfers++;
	} else if (L.myArmed && (g->sio.mode == GBA_SIO_NORMAL_8 || g->sio.mode == GBA_SIO_NORMAL_32) && GBASIONormalIsStart(g->sio.siocnt)) {
		if (g->sio.mode == GBA_SIO_NORMAL_8) GBASIONormal8FinishTransfer(&g->sio, (uint8_t) m->v, 0);
		else GBASIONormal32FinishTransfer(&g->sio, m->v, 0);
		L.myArmed = 0; L.xfers++;
	}
}

/* Runs every ~0.25 ms of emulated time: completes incoming transfers mid-frame and arms the GBA child. */
static void _bblPoll(struct mTiming* timing, void* ctx, uint32_t late) {
	UNUSED(ctx); UNUSED(late);
	if (!L.active) return;
	pthread_mutex_lock(&L.mx); _bblDrainLocked(0); pthread_mutex_unlock(&L.mx);
	if (L.platform == mPLATFORM_GBA && L.role == 1) {
		struct GBA* g = _bblGBA();
		if (g->sio.mode == GBA_SIO_MULTI) {
			if (L.rearmHold > 0) L.rearmHold--; /* give the game's interrupt handler time to load its next value */
			else { uint16_t v = g->memory.io[GBA_REG(SIOMLT_SEND)]; if (!L.myArmed || v != L.myV) _bblArm(v); }
		}
	}
	mTimingSchedule(timing, &L.poll, L.platform == mPLATFORM_GB ? 2048 : 4096);
}

/* ---------------- exported API (dlsym'd by the Black Book host) ---------------- */
RETRO_API int bblink_version(void) { return 1; }
/* role 0 = host (GBA parent), 1 = guest (GBA child). Call with the core idle (between frames). */
RETRO_API int bblink_attach(int role, bblink_tx_fn tx, void* user) {
	if (!core) return 1;
	if (!L.mxInit) { pthread_mutex_init(&L.mx, NULL); pthread_cond_init(&L.cv, NULL); L.mxInit = 1; }
	pthread_mutex_lock(&L.mx);
	L.qh = L.qt = 0; L.tx = tx; L.user = user; L.role = role ? 1 : 0;
	L.frame = L.peerFrame = 0; L.bias = L.peerBias = 0; L.peerWaiting = L.peerBye = 0; L.armFresh = 0; L.myArmed = 0; L.mySeq = 0; L.armSeq = 0;
	L.rtt = 0; L.xfers = L.timeouts = L.msgsIn = 0; L.lastIn = _bblMs(); L.rearmHold = 0;
	L.platform = core->platform(core);
	pthread_mutex_unlock(&L.mx);
	struct mTiming* timing;
	if (L.platform == mPLATFORM_GB) {
		memset(&L.gbd, 0, sizeof(L.gbd));
		L.gbd.init = _bblGBInit; L.gbd.deinit = _bblGBDeinit; L.gbd.writeSB = _bblGBWriteSB; L.gbd.writeSC = _bblGBWriteSC;
		GBSIOSetDriver(&_bblGB()->sio, &L.gbd);
		timing = &_bblGB()->timing;
	} else if (L.platform == mPLATFORM_GBA) {
		memset(&L.gbad, 0, sizeof(L.gbad));
		L.gbad.init = _bblGBAInit; L.gbad.deinit = _bblGBADeinit; L.gbad.reset = _bblGBAReset; L.gbad.setMode = _bblGBASetMode;
		L.gbad.handlesMode = _bblGBAHandles; L.gbad.connectedDevices = _bblGBAConnected; L.gbad.deviceId = _bblGBAId;
		L.gbad.writeSIOCNT = _bblGBAWriteSIOCNT; L.gbad.writeRCNT = _bblGBAWriteRCNT; L.gbad.start = _bblGBAStart;
		L.gbad.finishMultiplayer = _bblGBAFinishMulti; L.gbad.finishNormal8 = _bblGBAFinish8; L.gbad.finishNormal32 = _bblGBAFinish32;
		GBASIOSetDriver(&_bblGBA()->sio, &L.gbad);
		timing = &_bblGBA()->timing;
	} else return 2;
	L.poll.context = NULL; L.poll.name = "BB link"; L.poll.callback = _bblPoll; L.poll.priority = 0x31;
	mTimingDeschedule(timing, &L.poll);
	mTimingSchedule(timing, &L.poll, 1024);
	L.active = 1;
	return 0;
}
RETRO_API void bblink_detach(void) {
	if (!L.active) return;
	_bblSend(BBL_BYE, 0, 0);
	L.active = 0;
	if (core) {
		if (L.platform == mPLATFORM_GB) { mTimingDeschedule(&_bblGB()->timing, &L.poll); GBSIOSetDriver(&_bblGB()->sio, NULL); }
		else if (L.platform == mPLATFORM_GBA) { mTimingDeschedule(&_bblGBA()->timing, &L.poll); GBASIOSetDriver(&_bblGBA()->sio, NULL); }
	}
	pthread_mutex_lock(&L.mx); L.tx = NULL; pthread_mutex_unlock(&L.mx);
}
/* Any thread: a 16-byte message from the other phone. */
RETRO_API void bblink_rx(const uint8_t* data, size_t len) {
	if (len != 16 || !L.mxInit) return;
	struct BBLMsg m; memcpy(&m, data, 16);
	pthread_mutex_lock(&L.mx);
	int n = (L.qt + 1) % BBL_Q;
	if (n != L.qh) { L.q[L.qt] = m; L.qt = n; }
	L.msgsIn++; L.lastIn = _bblMs();
	pthread_cond_broadcast(&L.cv);
	pthread_mutex_unlock(&L.mx);
}
static int _bblMayRun(void) {
	if (_bblGone()) return 1;
	return L.peerWaiting || (int) L.frame - (int) L.peerFrame - L.bias <= BBL_SLACK;
}
/* Emulation thread, before each frame. Returns 1 to run the frame, 0 if we are too far ahead of the other
 * phone (waited up to maxWaitMs; call again). Handles queued link messages either way. */
RETRO_API int bblink_gate(int maxWaitMs) {
	if (!L.active) return 1;
	{ /* a core reset clears the timing queue: keep the mid-frame poll alive */
		struct mTiming* timing = L.platform == mPLATFORM_GB ? &_bblGB()->timing : &_bblGBA()->timing;
		if (!mTimingIsScheduled(timing, &L.poll)) mTimingSchedule(timing, &L.poll, 1024);
	}
	pthread_mutex_lock(&L.mx);
	_bblDrainLocked(0);
	long long end = _bblMs() + maxWaitMs;
	while (!_bblMayRun()) {
		long long left = end - _bblMs(); if (left <= 0) break;
		struct timespec ts; clock_gettime(CLOCK_REALTIME, &ts);
		long long ns = ts.tv_nsec + (left < 4 ? left : 4) * 1000000LL; ts.tv_sec += ns / 1000000000LL; ts.tv_nsec = ns % 1000000000LL;
		pthread_cond_timedwait(&L.cv, &L.mx, &ts);
		_bblDrainLocked(0);
	}
	int go = _bblMayRun();
	if (go) { L.frame++; _bblSend(BBL_FRAME, (uint32_t) L.bias, L.frame); if (L.frame % 30 == 1) _bblSend(BBL_PING, 0, (uint32_t) _bblMs()); }
	pthread_mutex_unlock(&L.mx);
	return go;
}
/* [rttMs, transfers, timeouts, framesAheadOfPeer, msSinceLastMessage, peerLeft] */
RETRO_API void bblink_stats(int out[6]) {
	pthread_mutex_lock(&L.mx);
	out[0] = L.rtt; out[1] = (int) L.xfers; out[2] = (int) L.timeouts; out[3] = ((int) L.frame - L.bias) - ((int) L.peerFrame - L.peerBias);
	out[4] = (int) (_bblMs() - L.lastIn); out[5] = L.peerBye;
	pthread_mutex_unlock(&L.mx);
}
