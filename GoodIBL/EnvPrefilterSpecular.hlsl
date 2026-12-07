// DecoupledShading technique, shader EnvPrefilterSpecular
//
// GGX split-sum prefilter of the equirect environment (Karis 2013). Each mip of
// PrefilteredEnv holds the environment convolved with a GGX lobe of a fixed
// roughness: mip m <-> roughness = m / (mipCount-1). Runtime specular then
// becomes a single trilinear lookup (IBL.hlsli evalIBLSpecular) plus an analytic
// EnvBRDF — no per-surfel Monte Carlo, so no noise and no equirect horizon ring
// (the lobe integral is solid-angle correct, unlike box mips).
//
// The .gg instantiates this ONE shader as 6 nodes, each bound to a different
// output mip via linkProperties UAVMipIndex, dispatched at that mip's size. The
// shader self-derives its roughness from the bound UAV's dimensions vs.
// PrefilterBaseRes, so all 6 nodes share this code unchanged.
//
// N = V = R = D assumption (Karis): we bake for the reflection direction itself.
// Source env is sampled UNROTATED (equirectUV(l, 0)); EnvRotationY is applied at
// the runtime lookup instead, so a single prefilter serves any rotation.
/*$(ShaderResources)*/

#include "IBL.hlsli"   // equirectUV, equirectDir, importanceSampleGGX_VNDF, ggxD, smithG1_GGX, envMipLevel

#define PREFILTER_SAMPLES 128u

/*$(_compute:main)*/(uint3 DTid : SV_DispatchThreadID)
{
    uint outW, outH;
    PrefilteredEnv.GetDimensions(outW, outH);
    if (DTid.x >= outW || DTid.y >= outH) return;

    uint baseRes  = /*$(Variable:PrefilterBaseRes)*/;
    uint mipCount = /*$(Variable:PrefilterMipCount)*/;
    // This mip index from the size ratio (base / this-mip-width), and roughness
    // linear across mips. log2 of a power-of-two ratio is exact in fp32.
    float mipLevel = log2(max(float(baseRes) / float(max(outW, 1u)), 1.0f));
    float roughness = (mipCount > 1u) ? (mipLevel / float(mipCount - 1u)) : 0.0f;
    roughness = saturate(roughness);
    float alpha = max(roughness * roughness, 1e-4f);

    // Output texel center -> reflection/normal/view direction (world, y-up).
    float2 uv = (float2(DTid.xy) + 0.5f) / float2(outW, outH);
    float3 N = equirectDir(uv);
    float3 V = N;
    float3 R = N;

    // Mip 0 / mirror: skip the integral, return the sharp environment.
    if (roughness <= 1e-3f)
    {
        PrefilteredEnv[DTid.xy] = float4(EnvTexture.SampleLevel(EnvSampler, equirectUV(R, 0.0f), 0.0f).rgb, 1.0f);
        return;
    }

    float3 prefiltered = float3(0.0f, 0.0f, 0.0f);
    float totalWeight = 0.0f;

    [loop]
    for (uint i = 0; i < PREFILTER_SAMPLES; ++i)
    {
        float2 xi = hammersley(i, PREFILTER_SAMPLES);
        float3 H = importanceSampleGGX_VNDF(xi, V, alpha, N);
        float3 L = reflect(-V, H);

        float NdotL = dot(N, L);
        if (NdotL <= 0.0f)
            continue;

        // Filtered importance sampling: pick a source mip whose texel solid angle
        // matches this sample's lobe slice, so a bright sun doesn't firefly.
        float NdotH = saturate(dot(N, H));
        float VdotH = saturate(dot(V, H));
        float pdf = ggxD(NdotH, alpha) * NdotH / max(4.0f * VdotH, 1e-6f);
        float mip = envMipLevel(EnvTexture, pdf, PREFILTER_SAMPLES);

        float3 Lenv = EnvTexture.SampleLevel(EnvSampler, equirectUV(L, 0.0f), mip).rgb;
        prefiltered += Lenv * NdotL;
        totalWeight += NdotL;
    }

    if (totalWeight > 1e-6f)
        prefiltered /= totalWeight;
    else
        prefiltered = EnvTexture.SampleLevel(EnvSampler, equirectUV(R, 0.0f), 0.0f).rgb;

    PrefilteredEnv[DTid.xy] = float4(prefiltered, 1.0f);
}

/*
Shader Resources:
    Texture EnvTexture     (as SRV)
    Texture PrefilteredEnv (as UAV) — one mip bound per node via UAVMipIndex
*/
