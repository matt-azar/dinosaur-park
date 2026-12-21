// The weighted crowd rig from shaders/person.gdshader. Rotate position and
// normal in the same plane. YZ, ZX and XY give the X, Y and Z axes.
void personJoint(inout vec2 v, inout vec2 n, vec2 pivot, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    mat2 turn = mat2(c, s, -s, c);
    v = pivot + turn * (v - pivot);
    n = turn * n;
}

// Person.POSE_* in order. Shoulder and elbow forward, arm out, forearm in.
// turn rotates the bent arm inward about its length.
vec4 personArm(int pose, bool left, out float turn) {
    turn = 0.0;
    switch (pose) {
        case 1: return vec4(-0.12, 0.25, 0.72, 1.3); // hands on hips
        case 2:
            turn = 1.2;
            return vec4(0.32, left ? 1.5 : 1.72, 0.0, 0.0); // folded
        case 3: return left ? vec4(0.0) : vec4(1.3, 0.12, 0.0, 0.0); // pointing
        case 4:
            turn = 0.42;
            return vec4(0.95, 2.05, 0.0, 0.0); // camera
        case 5:
            turn = left ? 0.55 : 0.0;
            return left ? vec4(1.15, 2.0, 0.0, 0.0) : vec4(0.0); // shading eyes
        case 6: return vec4(-0.34, -0.1, 0.0, 0.75); // hands behind back
        case 7: return vec4(2.65, 0.35, 0.0, 0.0); // cheering
        case 8: return vec4(0.5, 0.55, 0.0, 0.0); // seated
        default: return vec4(0.0);
    }
}

void posePerson(inout vec3 pos, inout vec3 normal, vec2 uv2, vec4 color,
                vec4 gait, vec4 look, float seconds) {
    vec3 rest = pos;
    int limb = int(floor(uv2.x));
    float weight = clamp(fract(uv2.x) * 4.0, 0.0, 1.0);
    float pivot = color.a * 2.0;
    float stride = gait.y;
    float mid_z = gait.z;
    float arm_x = gait.w;
    // Clinic patients turn first, then sit on the edge of the bed and
    // unfold their legs as the model frame rotates back. During pose 9
    // the two gaze fields carry independent hip and knee amounts.
    int pose = (int(look.y) >> 6) & 15;
    bool patient = pose == 9;
    float look_k = stride <= 0.0 && !patient ? look.w : 0.0;
    // Person.custom replaces phase with yaw when holding a gaze. A seated
    // guest still has bent knees, so the toe angle depends on the zero phase.
    float phase = look_k > 0.0 ? 0.0 : gait.x;
    float look_yaw = look.z;
    int za = int(look.x);
    int wa = int(look.y);
    int seed = (za >> 7) & 15;

    // The low bits vary carriage, arm swing, bounce and roll. Bit 3 skips.
    float own = float((seed & 7) > 0);
    float h1 = fract(float(seed & 7) * 0.37 + 0.13);
    float h2 = fract(float(seed & 7) * 0.61 + 0.29);
    float h3 = fract(float(seed & 7) * 0.83 + 0.57);
    float arm_k = mix(1.0, mix(0.55, 1.3, h1), own);
    float carry = mix(0.0, mix(-0.05, 0.4, h2), own);
    float lean_k = mix(0.0, mix(-0.03, 0.05, h3), own);
    float bounce_k = mix(1.0, mix(0.6, 1.5, h2), own);
    float roll_k = mix(1.0, mix(0.6, 1.6, h3), own);
    float skip = float((seed & 8) != 0);
    float walk = smoothstep(0.0, 0.2, stride);
    float run = smoothstep(0.46, 0.6, stride);
    float sn = stride / 0.42;
    float t = seconds + float(seed) * 1.7 + float(za & 127) * 0.37 + float(wa & 63) * 0.91;
    float sit = patient ? look.z : float(pose == 8) * (1.0 - walk);

    if (limb >= 1 && limb <= 4) {
        bool left = limb == 1 || limb == 3;
        float p = phase + (left ? 0.0 : 3.141592654);
        float below = weight * (1.0 - smoothstep(uv2.y - 0.035, uv2.y + 0.035, rest.y));
        float swing;
        float bend;
        float twist = 0.0;
        float spread = 0.0;
        float side = sign(rest.x);
        if (limb <= 2) {
            // Straighten at heel strike, flex under load and lift from the toe.
            swing = -(sin(p) + 0.22 * walk) * stride;
            float lift = pow(max(0.0, cos(p + 0.5)), 1.4);
            float land = pow(max(0.0, -sin(p + 0.5)), 4.0);
            bend = stride * (0.06 + (1.75 + 1.2 * run + 0.5 * skip) * lift + 0.3 * land);
            swing = mix(swing, -1.45, sit);
            bend = mix(bend, 1.45, patient ? look.w : sit);
            float foot = (1.0 - smoothstep(0.075, 0.115, rest.y)) * weight;
            float toes = -0.55 * bend * smoothstep(-0.2, 0.5, cos(p))
                         + 0.35 * stride * pow(max(0.0, sin(p)), 2.0);
            personJoint(pos.yz, normal.yz, vec2(0.085, mid_z - 0.02), toes * foot);
        } else {
            // Walk with a trailing forearm, pump it when running, drift at rest.
            float sw = sin(p) * stride * (0.62 + 0.5 * run + 0.3 * skip) * arm_k;
            float bw = mix(-0.26 - carry - max(0.0, -sw) * 0.9, -1.25 - 0.25 * sin(p), run);
            float si = 0.03 * sin(t * 0.8 + (left ? 0.0 : 2.1));
            float bi = -0.14 - 0.05 * sin(t * 0.6 + (left ? 0.0 : 1.3));
            swing = mix(si, sw, walk);
            bend = mix(bi, bw, walk);
            if (pose > 0 && walk < 1.0) {
                float turn;
                vec4 a = personArm(patient ? 8 : pose, left, turn);
                float amount = patient ? sit : 1.0 - walk;
                if (pose == 3 || pose == 4 || pose == 5 || pose == 7) {
                    amount *= smoothstep(-0.25, 0.25, sin(t * 0.42 + float(seed) * 0.9));
                }
                if (pose == 7) a.z += 0.12 * sin(t * 7.0 + (left ? 0.0 : 1.6));
                if (any(notEqual(a, vec4(0.0)))) {
                    swing = mix(swing, -a.x, amount);
                    bend = mix(bend, -a.y, amount);
                    personJoint(pos.xy, normal.xy, vec2(side * arm_x, uv2.y), -side * a.w * amount * below);
                    twist = -side * turn * amount * weight;
                    spread = side * a.z * amount * weight;
                }
            }
        }
        // Apply the knee/elbow first so the hip/shoulder carries the bent limb.
        personJoint(pos.yz, normal.yz, vec2(uv2.y, mid_z), bend * below);
        if (twist != 0.0) personJoint(pos.zx, normal.zx, vec2(mid_z, side * arm_x), twist);
        personJoint(pos.yz, normal.yz, vec2(pivot, mid_z), swing * weight);
        if (spread != 0.0) personJoint(pos.xy, normal.xy, vec2(side * arm_x * 0.85, pivot), spread);
    }

    // The head counters the shoulders while walking and glances about at rest.
    float twist = sin(phase) * stride * (0.22 + 0.1 * run) * roll_k;
    if (limb == 5) {
        float about = 0.55 * sin(t * 0.27) * smoothstep(-0.2, 0.6, sin(t * 0.13 + 1.3));
        float held = look_yaw * 0.78 + 0.07 * sin(t * 0.5);
        float yaw = mix(mix(about, held, look_k), -twist, walk);
        float nod = mix(0.06 * sin(t * 0.31) - 0.02, 0.035 * sn * sin(2.0 * phase) - 0.1 * run, walk)
                    + lean_k * 1.5;
        personJoint(pos.yz, normal.yz, vec2(pivot, mid_z), nod * weight);
        personJoint(pos.zx, normal.zx, vec2(mid_z, 0.0), yaw * weight);
    }
    if (limb != 1 && limb != 2) {
        float a = (twist + look_yaw * look_k * 0.22) * smoothstep(0.9, 1.42, rest.y);
        personJoint(pos.zx, normal.zx, vec2(mid_z, 0.0), a);
    }

    // Weight transfer, hip drop as the legs spread, and breathing.
    float upper = smoothstep(0.35, 0.95, rest.y);
    pos.x -= 0.02 * sn * cos(phase) * upper * walk * roll_k;
    pos.z += (0.06 * sn + 0.2 * run + lean_k) * max(rest.y - 0.9, 0.0) * upper * walk;
    pos.z += lean_k * 0.6 * max(rest.y - 0.9, 0.0) * upper * (1.0 - walk);
    pos.y -= 0.9 * (1.0 - cos(stride * abs(sin(phase))));
    pos.y += (0.05 * run + 0.012 * (bounce_k - 1.0) * walk + 0.07 * skip * walk) * abs(cos(phase));
    pos.x += 0.012 * sin(t * 0.4) * upper * (1.0 - walk);
    float chest = smoothstep(1.0, 1.2, rest.y) * (1.0 - smoothstep(1.3, 1.45, rest.y));
    if (limb == 0) pos.z += 0.004 * sin(t * 1.6) * chest * sign(rest.z - mid_z) * (1.0 - walk);
    pos.y -= 0.38 * sit;
    normal = normalize(normal);
}
