"""Turns a text-to-motion clip of Meshy (.fbx) into a .glb with one named animation, for clips_from_meshy.js.
blender --background --factory-startup --disable-autoexec --python motion_from_fbx.py -- IN.fbx OUT.glb NAME     Messages: OUT.glb.txt"""
import bpy, sys, traceback
src, out, name = sys.argv[sys.argv.index("--") + 1:][:3]
log = open(out + ".txt", "w", buffering=1)
try:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=src)
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    for o in list(bpy.data.objects):
        if o.type == "MESH": bpy.data.objects.remove(o)
    for b in rig.data.bones: print(b.name, "<", b.parent.name if b.parent else None, [round(x, 3) for x in rig.matrix_world @ b.head_local], file=log)
    a = rig.animation_data.action
    print("action", a.name, list(a.frame_range), "fps", bpy.context.scene.render.fps, "scale", list(rig.scale), file=log)
    bpy.context.scene.frame_start, bpy.context.scene.frame_end = (int(x) for x in a.frame_range)
    for other in list(bpy.data.actions):
        if other != a: bpy.data.actions.remove(other)
    a.name = name
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animations=True, export_animation_mode="ACTIVE_ACTIONS", export_force_sampling=True, export_optimize_animation_size=False)
    print("DONE", file=log)
except Exception: traceback.print_exc(file=log)
log.close()
