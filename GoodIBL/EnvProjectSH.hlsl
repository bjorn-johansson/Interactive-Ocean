// DecoupledShading technique, shader EnvProjectSH
//
// Projects the equirect environment (EnvTexture) into 9 order-2 SH coefficients
// (raw radiance projections L_lm), written to SHBuffer. Runs once per frame in a
// single thread — cheap (a few thousand coarse-mip taps) and immune to the
// cross-thread reduction bugs a parallel version would risk. The cosine-lobe
// convolution + 1/pi Lambert factors are applied at EVAL (SH.hlsli), so this
// stays a plain radiance integral.
//
// EnvRotationY is folded in at sample time -> coefficients are world-space, so
// evalSHIrradiance uses the world normal directly. EnvIntensity should be applied at eval.
/*$(ShaderResources)*/

#include "IBL.hlsli"   // equirectUV
#include "SH.hlsli"    // shBasis9

// Lat-long quadrature grid. 128x64 is ample for order-2 SH.
#define SH_GRID_W 128u
#define SH_GRID_H 64u
// Sample a coarse env mip so each tap integrates a footprint (stabilizes the
// low-order projection, kills fireflies). EnvTexture is 8192x4096; mip 5 = 256x128.
#define SH_SAMPLE_MIP 5.0f

/*$(_compute:main)*/(uint3 DTid : SV_DispatchThreadID)
{
    if (DTid.x != 0) return;

    float rotationY = /*$(Variable:EnvRotationY)*/;

    float3 coeffs[9];
    [unroll]
    for (uint c = 0; c < 9; ++c)
        coeffs[c] = float3(0.0f, 0.0f, 0.0f);

    const float dTheta = PI / float(SH_GRID_H);
    const float dPhi   = (2.0f * PI) / float(SH_GRID_W);

    for (uint iy = 0; iy < SH_GRID_H; ++iy)
    {
        // theta in (0, pi): polar angle from +Y (world up).
        float theta = (float(iy) + 0.5f) * dTheta;
        float sinT = sin(theta);
        float cosT = cos(theta);
        // Solid angle of this grid cell = sin(theta) * dTheta * dPhi.
        float dOmega = sinT * dTheta * dPhi;

        for (uint ix = 0; ix < SH_GRID_W; ++ix)
        {
            float phi = (float(ix) + 0.5f) * dPhi;
            // World direction, y-up. Matches equirectUV's atan2(z,x)/acos(y) mapping.
            float3 dir = float3(sinT * cos(phi), cosT, sinT * sin(phi));

            float3 L = EnvTexture.SampleLevel(EnvSampler, equirectUV(dir, rotationY), SH_SAMPLE_MIP).rgb;

            float b[9];
            shBasis9(dir, b);
            [unroll]
            for (uint c = 0; c < 9; ++c)
                coeffs[c] += L * (b[c] * dOmega);
        }
    }

    [unroll]
    for (uint o = 0; o < 9; ++o)
        SHBuffer[o] = float4(coeffs[o], 0.0f);
}

/*
Shader Resources:
    Texture EnvTexture (as SRV)
    Buffer  SHBuffer   (as UAV) — 9 x Float4, .rgb = L_lm radiance projection
*/
