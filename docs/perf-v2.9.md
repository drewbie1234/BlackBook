# v2.9 performance (web release build, headless Chrome 412x915, software GL on the box)
Before = v2.9-clean merge (4bbd799) + the same probe. After = v2.9. Three runs each.

Startup (ms from main() start; first frame is dominated by engine/CanvasKit start):
- before: firstFrame 607, 619, 630 (stores ready at ~17 ms)
- after:  firstFrame 621, 640, 790 (stores ready at ~16-24 ms)  -> no measurable change; Docs/Projects now load after the first frame.

Parts list scroll (600 seeded parts with photos, 3 passes down+up, 24.7 s):
- frames >20 ms: before 330 / 276 / 373 (avg 326); after 283 / 253 / 153 (avg 230)  -> about 30% fewer slow frames
- build P90: before 11.4 / 11.4 / 12.9 ms; after 11.7 / 10.2 / 9.3 ms
- raster P90: before 16.1 / 16.0 / 17.1 ms; after 16.3 / 15.6 / 13.0 ms
- decoded image cache at end: before 30.0 MB for 15 images; after 15.8 MB for 18 images (thumbnails decoded at 320 px)
- frame P50 16.7 ms in all runs (vsync-bound).
