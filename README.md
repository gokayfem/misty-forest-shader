# Misty forest: a single-pass shader

A looping, misty forest drawn by one WebGL2 fragment shader (`shader.out.glsl`, Shadertoy-style `mainImage`, no
textures): drifting mist in layers, light shafts, glowing mushrooms and lights, one seamless 6 second loop.

Live page (full screen, no controls): https://gokayfem.github.io/misty-forest-shader/

- It is paused on load (a still frame). Click or tap anywhere to start; click or tap again to pause and resume.
- `?size=640`, `?size=800` or `?size=1024` renders at a larger size (default 512 x 320, scaled to fill the window).
- `?live` runs the shader on every drawn frame instead of replaying one cached loop.
- Drawing is capped at 15 frames per second. Without WebGL2 the same taps play and pause `shader.mp4`, the same loop as video.

It is a procedural recreation of a painted reference made with [AnyVFX](https://github.com/gokayfem/anyvfx) and is
not an exact match of that reference.
