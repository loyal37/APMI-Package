# APMI Package decisions

- Keep AP-specific bone layouts and dispatch behavior based on AP captures. Do not carry over Endfield's bone-pool assumptions.
- Test Blender through the installed 4.5.7 executable and runtime behavior through private package copies and the published APMI Launcher. Exclude user Mods from test copies.
- Deploy at the existing launcher package location; preserve its settings path and back up Core/config before replacement.
- Follow LoyalTools' merged EFMI generator for `TextureOverride_EntryPoint_ComponentN`, the separate draw callback and the IB/index-count/first-index/category resource names. Use `match_first_vertex` and draw types from AP captures.
- Keep all compute bindings and dispatches in Core. Capture each native component's palette by pose-buffer identity. Allocate replacement output buffers from the exported size and restore the native draw state. Select previous-position passes by their explicit vertex shader filter.
- Use the installed EFMI 1.51 Core and current LoyalTools EFMI export source for the component layout and global vertex groups. Preserve private palette ranges and derive shared groups and instance anchors from the actual AP matrices.
- Collect native AP palettes at compute dispatch and resolve current and previous poses by their native output buffer identities in the merged module. A moved mesh retains its source's palette and uses the matching destination draw. Core owns the compute resource bindings.
- Reuse LoyalTools' existing APMI preset, ordinary EFMI Slot assignments and component resource names. Automatic marks derive from the captured main shading draw. Use `MaterialMap` for the verified tint mask and leave the shared lighting ramp available to mark manually.
- The LoyalTools integration was implemented locally after the plan was presented and the user requested the add-on changes.
