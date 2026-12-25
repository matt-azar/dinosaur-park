#version 450

layout(set = 0, binding = 0) uniform sampler2D pastureTex;
layout(set = 1, binding = 1, std140) uniform Pasture { vec4 scale; } pasture;
layout(set = 1, binding = 0, std140) uniform Camera {
    mat4 mvp;
    vec4 eye_start;
    vec4 sky_end;
    vec4 details;
    vec4 sunlight;
    vec4 graphics;
    vec4 weather;
    vec4 environment;
} camera;

layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 2) in vec4 color;

layout(location = 0) out vec3 paint;
layout(location = 1) out vec3 to_eye;
layout(location = 2) flat out vec4 haze;
layout(location = 3) flat out float start;

// With MSAA a pixel center may fall outside this triangle. Sample the
// covered part so fract(worldXZ/cell) cannot wrap to the opposite curb.
centroid layout(location = 4) out vec2 worldXZ;
layout(location = 5) flat out vec3 material;
layout(location = 6) out vec3 cover;

layout(location = 7) flat out vec4 solar;
layout(location = 8) flat out float warmth;

layout(location = 9) flat out vec4 climate;
layout(location = 10) out vec3 surfaceNormal;
layout(location = 11) out float worn;

layout(location = 12) flat out float eyeHeight;
layout(location = 14) flat out vec2 atmosphere;
layout(location = 13) out vec4 land; // height above water, dryness, road neighbors, cell size

void main() {
    eyeHeight = camera.eye_start.y;
    surfaceNormal = normal;
    worn = 0.0;
    climate = camera.weather;
    atmosphere = camera.environment.yw;
    solar = camera.sunlight;
    warmth = camera.details.w;
    worldXZ = position.xz;
    material = vec3(-1.0, camera.details.x, camera.graphics.z);
    cover = vec3(0);
    land = vec4(0);
    if (color.a <= -16.0) {
        // terrain.curveTag stores the route separately from its meadow.
        // Unpack corner weights before interpolation, keep the route flat.
        material.x = -color.a;
        uint data = uint(color.r);
        cover = vec3(data & 31u, (data >> 5u) & 63u, (data >> 11u) & 63u) / vec3(31.0,63.0,63.0);
        land = vec4(color.b, float(data >> 17u)/127.0, 0.0, camera.details.z);
        if (pasture.scale.x > 0.0)
            worn = textureLod(pastureTex, worldXZ * pasture.scale.x, 0.0).r;
    } else if (color.a >= 2.0) {
        uint data = uint(color.a) - 2u;
        uint type = data & 7u;
        data >>= 3u;
        material.x = float(type);
        if ((type == 0u || type == 3u) && pasture.scale.x > 0.0)
            worn = textureLod(pastureTex, worldXZ * pasture.scale.x, 0.0).r;
        if (type == 1u || type == 2u || type == 5u || type == 6u) {
            cover = vec3(float(data), camera.details.z, 0.0);
        } else {
            // terrain.paint packs corner weights and the road verge into
            // the same space as paved cells' way codes. Keep brightness in paint.g.
            cover = vec3(data & 31u, (data >> 5u) & 63u, (data >> 11u) & 63u) / vec3(31.0,63.0,63.0);
            land = vec4(color.b, color.r, float(data >> 17u), camera.details.z);
        }
    }
    if (color.a == -6.0) {
        // A backdrop at infinity for the title exhibit and loading plate.
        gl_Position = vec4(position.xy, 1.0, 1.0);
        worldXZ = position.xy;
        start = -3.0;
        paint = vec3(0);
        to_eye = vec3(0);
        haze = camera.sky_end;
        return;
    }
    if (color.a == -7.0 || color.a == -8.0 || color.a == -11.0 || color.a == -12.0) material.x = color.a;
    if (color.a == -2.0) {
        material.z = camera.environment.x;
        // Camera rows are scaled right, scaled up and unit forward.
        mat4 rows = transpose(camera.mvp);
        vec3 x = rows[0].xyz, y = rows[1].xyz;
        to_eye = rows[3].xyz + x * (position.x / dot(x,x)) + y * (position.y / dot(y,y));
        gl_Position = vec4(position.xy, 1.0, 1.0);
        // Continue the open ocean beyond the finite grid on the far plane.
        // The sky marker carries the sea level in its red channel.
        worldXZ = camera.eye_start.xz;
        cover = vec3(camera.eye_start.y - color.r, camera.eye_start.w, 0.0);
        paint = vec3(0.0);
        haze = camera.sky_end;
        start = -1.0;
        return;
    }
    bool hud = color.a == -1.0;
    if (hud) material.x = -9.0;
    vec3 world = position;
    bool blade = color.a == -4.0 || color.a == -5.0;
    if (blade || color.a == -13.0) {
        float limit = 24.0 + 24.0*camera.graphics.y;
        float fade = smoothstep(0.68*limit,limit,distance(camera.eye_start.xyz,position));
        world.y -= 1.65*fade;
        if (blade) {
            // Clump attributes carry the root XZ and height of each point.
            // Draw each shoot at one stage of growth, including petals.
            surfaceNormal = vec3(0,1,0);
            vec2 cut = pasture.scale.x > 0.0 ? textureLod(pastureTex,normal.xz*pasture.scale.x,0.0).rg : vec2(0);
            float scale = normal.y < 0.0 ? 1.0 : 1.0-0.57*cut.g;
            world.y -= 0.75*cut.r + (1.0-scale)*normal.y;
            if (color.a == -4.0) {
                float phase = camera.details.x*(6.2831853/4096.0);
                float wind = sin(dot(normal.xz,vec2(0.55,0.37))+phase*1519.0)
                           + 0.48*sin(dot(normal.xz,vec2(1.46,-0.73))-phase*2371.0);
                world.xz += wind * vec2(0.055,0.024) * scale * (1.0-fade) * (1.0+climate.y);
            }
        }
    }
    gl_Position = hud ? vec4(position.xy, 0.0, 1.0) : camera.mvp * vec4(world, 1.0);
    paint = color.rgb;
    if (blade && paint.g > paint.r && paint.g > paint.b) {
        // Dry the blades and leave the flower heads intact.
        float lum = dot(paint, vec3(0.3,0.5,0.2));
        paint = mix(paint, lum*vec3(1.45,1.12,0.58), 0.65*climate.z);
    }
    if (hud && normal.z == -1.0) {
        // Translucent map marks use normal.x for coverage.
        to_eye = normal;
        start = -4.0;
        haze = vec4(0.0);
        return;
    }
    if (hud && (normal.z == 1.0 || normal.z == 2.0)) {
        // HUD rectangles and glyphs share one ordered stream. For an
        // atlas quad the normal field carries its UV coordinates.
        to_eye = normal;
        start = -2.0;
        haze = vec4(0.0);
        return;
    }
    if (color.a == -14.0) {
        // Drifting dust. The corners carry local UV and a normalized age.
        material.x = -14.0;
        cover = normal;
        surfaceNormal = vec3(0,1,0);
    } else if (color.a == -10.0) {
        // A track uses two triangles and the normal to carry its local
        // coordinates and footprint shape. Red holds the current opacity.
        material = vec3(-10.0, camera.details.x, color.r);
        cover = normal;
        surfaceNormal = vec3(0,1,0);
        paint = normal.z > 1.5 ? vec3(0.42,0.02,0.02) : vec3(0.08,0.06,0.04);
    } else if (color.a == -15.0) {
        // A tool's outline or tint (marks.zig), unlit. The normal holds
        // opacity, place across the ribbon and profile.
        material.x = -15.0;
        cover = normal;
        surfaceNormal = vec3(0);
    } else if (color.a == -3.0) {
        material.x = -3.0;
        material.z = camera.environment.x;
        land.w = camera.details.z;
    } else if (!hud && dot(surfaceNormal, surfaceNormal) > 0.0) {
        if (eyeHeight <= -60.0) {
            vec3 n = normalize(surfaceNormal);
            vec3 sun = solar.xyz;
            vec3 bounce = mix(vec3(0.43, 0.42, 0.50), vec3(0.58, 0.70, 0.84), 0.5 + 0.5 * n.y);
            vec3 light = bounce * mix(vec3(0.45,0.59,0.76),vec3(1),solar.w)
                       + mix(vec3(0.80,0.63,0.35),vec3(1.04,0.54,0.21),warmth) * solar.w * max(dot(n, sun), 0.0);
            // Vertex colors and the default SDR target both use sRGB values.
            paint *= sqrt(light);
        }
        paint *= mix(0.80 + 0.20*camera.graphics.w, 1.0, solar.w + climate.w);
    }
    to_eye = camera.eye_start.xyz - world;
    haze = camera.sky_end;
    start = hud ? haze.w : camera.eye_start.w;
}
