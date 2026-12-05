/* Black Book GBA link test ROM (MIT). Hold A at boot = parent / clock owner.
 * Phase 1: 2-player multiplayer mode, 256 transfers: parent sends 0x1000+i, child 0x2000+i.
 * Phase 2: normal 32-bit mode, 64 transfers: master 0xABC00000+i (internal clock), slave 0x5EE00000+i.
 * Results in EWRAM: u16 r1[256] at 0x02000000, u32 r2[64] at 0x02000400, u16 0xAA55 at 0x02000800 when done. */
typedef unsigned short u16; typedef unsigned int u32; typedef volatile unsigned short vu16; typedef volatile unsigned int vu32;
#define R16(a) (*(vu16*)(a))
#define R32(a) (*(vu32*)(a))
#define SIOCNT R16(0x04000128)
#define RCNT R16(0x04000134)
#define IF R16(0x04000202)
int main(void){
  R16(0x04000000)=0x0403;
  for (volatile int d=0; d<2000; d++) {}
  int parent = !(R16(0x04000130) & 1);
  vu16* r1 = (vu16*)0x02000000; vu32* r2 = (vu32*)0x02000400;
  RCNT = 0; SIOCNT = 0x6003;            /* multi, IRQ on, 115200 */
  for (int i = 0; i < 256; i++) {
    R16(0x0400012A) = (parent ? 0x1000 : 0x2000) + i;
    if (parent) { for (volatile int d=0; d<200; d++) {} SIOCNT = SIOCNT | 0x80; while (SIOCNT & 0x80) {} IF = 0x80; r1[i] = R16(0x04000122); }
    else { while (!(IF & 0x80)) {} IF = 0x80; r1[i] = R16(0x04000120); }
  }
  SIOCNT = 0; RCNT = 0;
  SIOCNT = 0x5000 | (parent ? 1 : 0);   /* normal 32-bit, IRQ on, internal clock for the master */
  for (int i = 0; i < 64; i++) {
    R32(0x04000120) = (parent ? 0xABC00000u : 0x5EE00000u) + i;
    if (parent) { for (volatile int d=0; d<400; d++) {} SIOCNT = SIOCNT | 0x80; while (SIOCNT & 0x80) {} IF = 0x80; }
    else { SIOCNT = SIOCNT | 0x80; while (!(IF & 0x80)) {} IF = 0x80; }
    r2[i] = R32(0x04000120);
  }
  R16(0x02000800) = 0xAA55;
  for (;;) {}
}
