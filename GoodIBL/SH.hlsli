// Order-2 (9-coefficient) spherical harmonics for environment diffuse irradiance.
//
// The env is a static convolution; instead of Monte-Carlo integrating a cosine
// lobe per surfel every frame (IBL.hlsli's old evalIBLDiffuse), we project the
// environment into 9 SH coefficients ONCE (EnvProjectSH.hlsl) and evaluate the
// irradiance polynomial per surfel. Zero variance, no beams, no horizon ring.
//
// Convention: the projection folds the cosine-lobe convolution (Ramamoorthi &
// Hanrahan 2001, the A_l terms) AND the 1/pi Lambert term into the stored
// coefficients, so evalSHIrradiance returns *pre-albedo diffuse light* directly
// — matching evalIBLDiffuse's old contract (albedo applied later at reconstruct).
// EnvIntensity and (1-metallic) are applied by the caller at eval time.
//
// Coefficients are stored WORLD-SPACE (EnvRotationY folded in at projection),
// so evaluation uses the world normal directly with no rotation.

#ifndef SH_HLSLI
#define SH_HLSLI

#ifndef PI
#define PI 3.14159265359f
#endif

// Real SH basis constants Y_l^m(n), l=0..2 (9 terms). n is a unit vector.
//   Y00                       = 0.282095
//   Y1-1,Y10,Y11              = 0.488603 * (y, z, x)
//   Y2-2,Y2-1,Y21             = 1.092548 * (x*y, y*z, x*z)
//   Y20                       = 0.315392 * (3z^2 - 1)
//   Y22                       = 0.546274 * (x^2 - y^2)
// (z is the world up axis here — the env's y-up — we pass n as (x,y,z) with y up,
//  but SH is axis-agnostic as long as projection and eval use the SAME mapping.)
#define SH_Y0   0.282095f
#define SH_Y1   0.488603f
#define SH_Y2a  1.092548f
#define SH_Y2b  0.315392f
#define SH_Y2c  0.546274f

// Cosine-lobe convolution factors A_l (Ramamoorthi 2001), pre-divided by pi so
// the 1/pi Lambert term is already included. Irradiance E(n) = sum_l A_l * L_lm * Y_lm,
// and diffuse exitance (pre-albedo) = E(n)/pi. Folding both:
//   hat A_0 = A_0/pi = 1.0            (A_0 = pi)
//   hat A_1 = A_1/pi = 2/3            (A_1 = 2pi/3)
//   hat A_2 = A_2/pi = 1/4            (A_2 = pi/4)
#define SH_A0 1.0f
#define SH_A1 0.666666667f
#define SH_A2 0.25f

// Evaluate the 9 basis functions for direction n into b[9].
void shBasis9(float3 n, out float b[9])
{
    b[0] = SH_Y0;
    b[1] = SH_Y1 * n.y;
    b[2] = SH_Y1 * n.z;
    b[3] = SH_Y1 * n.x;
    b[4] = SH_Y2a * (n.x * n.y);
    b[5] = SH_Y2a * (n.y * n.z);
    b[6] = SH_Y2b * (3.0f * n.z * n.z - 1.0f);
    b[7] = SH_Y2a * (n.x * n.z);
    b[8] = SH_Y2c * (n.x * n.x - n.y * n.y);
}

// Per-band convolution weight for coefficient index i (l = 0,1,1,1,2,2,2,2,2).
float shConvWeight(uint i)
{
    if (i == 0) return SH_A0;
    if (i < 4)  return SH_A1;
    return SH_A2;
}

// Evaluate pre-albedo diffuse irradiance from projected coefficients.
// coeffs[i] are the raw radiance projections L_lm (see EnvProjectSH.hlsl); the
// cosine-lobe + 1/pi factors are applied here via shConvWeight so the projection
// stays a plain radiance integral.
float3 evalSHIrradiance(float3 coeffs[9], float3 n)
{
    float b[9];
    shBasis9(normalize(n), b);
    float3 result = float3(0.0f, 0.0f, 0.0f);
    [unroll]
    for (uint i = 0; i < 9; ++i)
        result += coeffs[i] * (b[i] * shConvWeight(i));
    return max(result, 0.0f);
}

#endif // SH_HLSLI
