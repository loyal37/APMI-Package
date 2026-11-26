# APMI Package tasks

- [x] Reproduce AP compute skinning against captured dispatch inputs and outputs.
- [x] Implement APMI Core 0.2.0 and verify it through isolated XXMI/worker/GPU tests.
- [x] Extract AP meshes with raw vertex streams, per-component weight palettes and texture evidence.
- [x] Implement standalone Blender import/export and test unchanged, edited and changed-topology round trips.
- [x] Follow the user's EFMI merged-skeleton template for INI entry points, draw command lists and LoyalTools resource names. Move all compute commands into Core 0.2.2.
- [x] Extract and round-trip the current character's `d9cf7935` component. Test the generated template against real AP draws and confirm restoration after removing the temporary mod.
- [x] Prepare and present the LoyalTools integration plan before add-on changes.
- [x] Integrate the existing LoyalTools APMI preset and verify extraction, import, automatic and manual Slot marks, blueprint export and the current character's main shading bindings.
- [x] Build AP merged-skeleton capture and resolve, expose it in LoyalTools, and verify cross-component edits and geometry on the current role.
- [ ] Broaden real-game coverage to additional mesh edits, other characters and LOD transitions.
- [x] Capture the same character's palettes in one frame and verify the per-component bone mapping for merged-skeleton export.

Work locally. Use captured AP rest geometry and component bone palettes as the authoring inputs.
