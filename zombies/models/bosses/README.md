# Boss models

Drop boss zombie models (fbx, glb, gltf, blend) here, then run the sprite baker
scene (zombies/sprite_baker.tscn, F6) and press **Import zombies**, then **Bake bosses**.

They must use the zombie rig's bone names (they are bound to the shared skeleton in
zombies/zombie.tscn). A model whose own rig is taller keeps its size through
ZombieVariant.fltModelScale; the import report warns about missing bones or
different proportions. Variants land in zombies/variants/bosses/ and are listed in
zombies/boss_roster.tres. How many bosses join the horde, and how big and tough
they are, is set on the Horde node (Bosses group).
