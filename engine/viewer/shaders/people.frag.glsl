// Person.palette() stores these four rows as RGB8. The guest row already
// carries the same packed indices used by shaders/person_surface.gdshaderinc.
const uint personShirts[16] = uint[](
    0xd1332du, 0x3366d1u, 0xf2cc38u, 0x3f9e4cu, 0xefefe5u, 0x844cadu, 0xf27f28u, 0x2d9e9eu,
    0xea8ca5u, 0x2d3860u, 0x8cbfeau, 0x7f8c47u, 0x8c8e93u, 0xf27266u, 0xa8996bu, 0x3d72c6u);
const uint personPants[8] = uint[](
    0x384466u, 0x9e8e66u, 0x3f3f44u, 0x6b84adu, 0x1e1e21u, 0x5b6642u, 0x6b4c33u, 0xd8d3c1u);
const uint personSkin[6] = uint[](
    0xf4ccadu, 0xe5b28cu, 0xc6916bu, 0x9e6d4cu, 0x724c33u, 0x513526u);
const uint personHair[8] = uint[](
    0x110f0cu, 0x332114u, 0x603d21u, 0x7f3819u, 0xc69e56u, 0xe5cc8cu, 0x8c8984u, 0xdbd8d3u);

vec3 personColor(uint rgb) {
    return vec3(rgb >> 16, (rgb >> 8) & 255u, rgb & 255u) / 255.0;
}

// mask is COLOR.rg and the interpolated hair flag (UV2.y < 0).
// complexion is skin_mask.rga: coverage, shading and inverse eye ivory.
vec3 paintPerson(vec3 albedo, vec3 mask, vec3 complexion, vec4 look) {
    int za = int(look.x);
    int wa = int(look.y);
    vec3 shirt = personColor(personShirts[za & 15]);
    vec3 pants = personColor(personPants[(za >> 4) & 7]);
    vec3 skin = personColor(personSkin[min(wa & 7, 5)]);
    vec3 hair = personColor(personHair[(wa >> 3) & 7]);
    float light = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
    vec3 c = mix(albedo, shirt * (0.40 + light), mask.r * 0.72);
    c = mix(c, pants * (0.40 + light), mask.g * 0.63);
    c = mix(c, hair * (0.35 + light), mask.b * 0.60);
    vec3 face = skin * (complexion.y * 1.55) + vec3(0.89, 0.84, 0.75) * (1.0 - complexion.z);
    return mix(c, face, complexion.x);
}
