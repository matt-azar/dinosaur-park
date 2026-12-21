// +Z is the snout. Radii and submersion are in model space. Frequencies
// close on whole cycles as the shared game clock wraps at 4096 seconds.
void poseFish(inout vec3 p, inout vec3 n, inout vec3 pigment, vec4 swim, float seconds) {
    float clockAngle = seconds * (6.283185307 / 4096.0);
    float a = clockAngle * swim.y + swim.z;
    vec2 radial = vec2(cos(a), sin(a));
    mat2 heading = mat2(radial, vec2(-radial.y, radial.x)) * sign(swim.y);

    // The wave travels from the shoulder to the fork. Transform the normal
    // with the slope of the same wave so the silver stripe turns with it.
    float beat = clockAngle * 4563.0 + swim.z * 5.0 + p.z * 4.0;
    float tail = max(0.3 - p.z, 0.0);
    p.x += 0.12 * tail * sin(beat);
    if (tail > 0.0) n.z -= n.x * 0.12 * (4.0 * tail * cos(beat) - sin(beat));

    // One in 25 fish can breach. Ease into and out of the arc underwater
    // so neither the nose nor the tail snaps around at the waterline.
    if (swim.w > 0.0) {
        float k = fract(seconds * (57.0 / 4096.0) + swim.z * 0.37) * (4096.0 / 57.0);
        if (k < 1.0) {
            float pitch = 0.9 * (1.0 - 2.0*k) * smoothstep(0.0, 0.18, min(k, 1.0-k));
            mat2 tip = mat2(cos(pitch), -sin(pitch), sin(pitch), cos(pitch));
            p.yz = tip * p.yz;
            n.yz = tip * n.yz;
            p.y += 1.6 * sin(3.141592654 * k);
        }
    }
    p.xz = radial * swim.x + heading * p.xz;
    n.xz = heading * n.xz;
    float exposed = smoothstep(-0.12, 0.04, p.y - abs(swim.w));
    pigment *= mix(vec3(0.36, 0.44, 0.50), vec3(1.0), exposed);
}
