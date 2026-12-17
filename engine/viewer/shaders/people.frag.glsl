// Palette.dress_guests replaces the first two rows of Person.palette()
// at warm-up, capping cloth saturation at 0.6. Preserve the packed
// indices, the two uniform shirts, skin tones and hair colors.
const uint personShirts[16] = uint[](
    0x9e503fu, 0x4f6a86u, 0xc6974fu, 0x3f7f6du, 0xe9dcc0u, 0x6a6590u, 0xc6974fu, 0x3f7f6du,
    0xb67a6eu, 0x3a3936u, 0x4f6a86u, 0xb9a77au, 0xb9a77au, 0x9e503fu, 0xa8996bu, 0x3d72c6u);
const uint personPants[8] = uint[](
    0x4f6a86u, 0xb9a77au, 0x3a3936u, 0x6a6590u, 0x3a3936u, 0x3f7f6du, 0x9e503fu, 0xe9dcc0u);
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
