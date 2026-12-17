//! CPU checks for the optional viewer. Input uses the portable adapter in unit.zig.
test {
    _ = @import("../view.zig");
    _ = @import("../world/weather.zig");
    _ = @import("../saves/slot_test.zig");
    _ = @import("../ui/management/filing.zig");
    _ = @import("../ui/management/islands.zig");
    _ = @import("../ui/management/credits.zig");
    _ = @import("../presentation/rendering/mesh.zig");
    _ = @import("../presentation/audio/scene.zig");
    // The regular unit build uses the browser event adapter. The native
    // sound check also opens the SDL dummy device with the real cue bank.
    if (@hasDecl(@import("sdl"), "SDL_InitSubSystem")) _ = @import("audio_test.zig");
    _ = @import("../presentation/rendering/land_paint.zig");
    _ = @import("../ui/hud/minimap.zig");
    _ = @import("../ui/management/preferences.zig");
    _ = @import("../ui/management/designs.zig");
    _ = @import("../ui/management/designs_form.zig");
    _ = @import("../ui/management/scenario.zig");
    _ = @import("../game/missions/scenario_test.zig");
    _ = @import("../core/assets/png.zig");
    _ = @import("../core/assets/glb.zig");
    _ = @import("../presentation/rendering/bounds.zig");
    _ = @import("../presentation/distant_trees.zig");
    _ = @import("../presentation/near_trees.zig");
    _ = @import("../presentation/sun.zig");
    _ = @import("../presentation/shot.zig");
    _ = @import("../presentation/platform/snapshot.zig");
    _ = @import("../presentation/people.zig");
    _ = @import("../presentation/models.zig");
    _ = @import("../presentation/shoals.zig");
    _ = @import("../presentation/animation/dino_rig.zig");
    _ = @import("../presentation/places.zig");
    _ = @import("../presentation/rendering/camera.zig");
    _ = @import("../presentation/scenery.zig");
    _ = @import("../presentation/terrain.zig");
    _ = @import("../presentation/meadow.zig");
    _ = @import("../presentation/wild_cover.zig");
    _ = @import("../presentation/wild_splash.zig");
    _ = @import("../presentation/cockpit.zig");
    _ = @import("../presentation/survival.zig");
    _ = @import("../presentation/aim_fx.zig");
    _ = @import("../presentation/vehicle_wheels.zig");
    _ = @import("../presentation/landmarks.zig");
    _ = @import("../presentation/residents.zig");
    _ = @import("../ui/hud/hud.zig");
    _ = @import("../presentation/edit.zig");
}
