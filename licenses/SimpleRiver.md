# Simple River

The river material adapts the CC0 shader published by Vuicik1989 on Godot Shaders. [Original shader and CC0 declaration](https://godotshaders.com/shader/simple-river/).

Petcraft uses the two scrolling noise samples, world-space vertex waves, screen-color refraction and depth-dependent foam. Local changes reconstruct depth using the active renderer's clip-space range, supply baked seamless noise, and add shallow-water caustics, distance tint and a waterfall impact zone. The linked demo's art is not bundled.
