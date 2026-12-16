// Unnamed technique, shader PSOcean
// Ocean PBR Shader (Pure Split-Sum Sky IBL + Transmitted Sky Crest SSS + Snell's-Window Caustics)
/*$(ShaderResources)*/

#include "CookTorrance.hlsl"
#include "GoodIBL/IBL.hlsli"

struct PSInput // AKA VSOutput
{
    float4 position     : SV_POSITION;
    float3 worldPos     : TEXCOORD0;
    float2 baseXZ       : TEXCOORD1;
    float3 displacement : TEXCOORD2;
};

struct PSOutput
{
    float4 colorTarget : SV_Target0;
};
float3 ApplyEWaveNormal(float3 oceanNormal, float2 baseXZ)
{
    float eWaveSimSize = /*$(Variable:_EWaveSimSize)*/;
    const float texelStep = 1.0f / float(/*$(Variable:_EWaveResolution)*/.x);
    float dx = eWaveSimSize * texelStep;

    // baseXZ must be the UNDISPLACED vertex XZ (before adding .zw in the vertex shader)
    float2 uv = (baseXZ - /*$(Variable:_EWavePosition)*/) / eWaveSimSize + 0.5f;
    float2 edgeFade = smoothstep(0.0f, 0.05f, uv) * (1.0f - smoothstep(0.95f, 1.0f, uv));
    float mask = edgeFade.x * edgeFade.y;

    // Early out outside the eWave patch
    if (mask <= 0.0f)
        return oceanNormal;

    // Sample .xzw = (height, Dx, Dz) using the same 3 taps
    float3 sC = _eWaveDisplacementTexturePS.SampleLevel(LinearClamp, uv, 0).xzw;
    float3 sR = _eWaveDisplacementTexturePS.SampleLevel(LinearClamp, uv + float2(texelStep, 0.0f), 0).xzw;
    float3 sU = _eWaveDisplacementTexturePS.SampleLevel(LinearClamp, uv + float2(0.0f, texelStep), 0).xzw;

    // Match whatever scalar you multiply .zw by in the vertex shader (1.0f if unscaled)
    float horizScale = 1.0f;

    float3 dR = (sR - sC) * mask;
    float3 dU = (sU - sC) * mask;

    // Displaced surface tangents along +X and +Z
    float3 Tx = float3(dx + dR.y * horizScale, dR.x, dR.z * horizScale);
    float3 Tz = float3(dU.y * horizScale, dU.x, dx + dU.z * horizScale);

    // True eWave normal from cross(Tz, Tx), converted to slope (dh/dx, dh/dz)
    float3 eWaveN = cross(Tz, Tx);
    float2 eWaveSlope = -eWaveN.xz / max(eWaveN.y, 1e-4f);

    // Combine slopes with existing ocean normal (N = normalize(-dh/dx, 1, -dh/dz))
    float2 oceanSlope = -oceanNormal.xz / max(oceanNormal.y, 1e-4f);
    float2 totalSlope = oceanSlope + eWaveSlope;

    return normalize(float3(-totalSlope.x, 1.0f, -totalSlope.y));
}


// Exact Schlick Fresnel for dielectric water (avoids sclamp horizon attenuation in CookTorrance.hlsl)
float3 FresnelWater(float cosTheta, float3 F0)
{
    float b = saturate(1.0f - cosTheta);
    float b2 = b * b;
    return F0 + (1.0f - F0) * (b2 * b2 * b);
}

// Procedural dual-layer wave interference caustics projected onto the refracted seabed
float ComputeProceduralCaustics(float2 xz)
{
    float2 p1 = xz * 1.35f;
    float2 p2 = float2(xz.x * 0.866f - xz.y * 0.5f, xz.x * 0.5f + xz.y * 0.866f) * 1.75f;

    float w1 = sin(p1.x + sin(p1.y * 1.3f)) + cos(p1.y + cos(p1.x * 1.1f));
    float w2 = sin(p2.x - cos(p2.y * 1.2f)) + cos(p2.y - sin(p2.x * 1.4f));

    float ridge1 = 1.0f - abs(w1 * 0.5f);
    float ridge2 = 1.0f - abs(w2 * 0.5f);
    return pow(saturate(ridge1 * ridge2), 3.0f) * 1.25f;
}

PSOutput PSOcean(PSInput input)
{
    PSOutput ret = (PSOutput)0;

    float layerSimulationSizes[4] = {
        float(/*$(Variable:SimulationSizeInMeters1)*/),
        float(/*$(Variable:SimulationSizeInMeters2)*/),
        float(/*$(Variable:SimulationSizeInMeters3)*/),
        float(/*$(Variable:SimulationSizeInMeters4)*/)
    };

    bool useLayer[4] = {
        /*$(Variable:_UseLayer1)*/,
        /*$(Variable:_UseLayer2)*/,
        /*$(Variable:_UseLayer3)*/,
        /*$(Variable:_UseLayer4)*/
    };

    // 1. Compute distance and find finest active wave cascade as the reference scale
    float3 cameraPos = /*$(Variable:CameraPos)*/;
    float3 toCam = cameraPos - input.worldPos;
    float dist = length(toCam);
    float3 V = toCam / max(dist, 1e-4f);

    float minSimSize = 1e9f;
    [unroll]
    for (int j = 0; j < 4; ++j)
    {
        if (useLayer[j])
            minSimSize = min(minSimSize, layerSimulationSizes[j]);
    }
    minSimSize = max(minSimSize, 1e-3f);

    float filterStartDist = max(float(/*$(Variable:_MoireFilterStartDist)*/), 0.0f);
    float filterSoftness  = max(float(/*$(Variable:_MoireFilterSoftness)*/), 0.05f);

    // 2. Accumulate wave slopes with a C1-smooth start and C-infinity tail (zero hard cutoffs)
    float2 totalSlope = float2(0.0f, 0.0f);
    float filteredVariance = 0.0f;

    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (!useLayer[i])
            continue;

        // Larger wave cascades automatically stay sharp proportionally further out
        float cascadeScale = layerSimulationSizes[i] / minSimSize;
        float cascadeStart = filterStartDist * cascadeScale;
        float transitionWidth = max(cascadeStart * filterSoftness, 1e-3f);

        // 1.0 up to cascadeStart, then rolls off smoothly without ever hitting a hard edge
        float x = max(0.0f, dist - cascadeStart) / transitionWidth;
        float cascadeWeight = 1.0f / (1.0f + x * x);

        float2 uv = input.baseXZ / layerSimulationSizes[i];
        float w = (float(i) + 0.5f) / 4.0f;
        totalSlope += _OceanSlopeTextures.Sample(LinearWrap, float3(uv, w)).xy * cascadeWeight;

        // Convert filtered wave slopes into microfacet roughness to preserve distant sheen
        filteredVariance += (1.0f - cascadeWeight) * 0.0025f;
    }

    // 3. Construct world-space normal and horizon-safe reflection vector
    float3 N = normalize(float3(-totalSlope.x, 1.0f, -totalSlope.y));
    if (/*$(Variable:_eWave)*/)
        N = ApplyEWaveNormal(N, input.baseXZ);

    float NdotV = saturate(dot(N, V));

    float3 R = reflect(-V, N);
    R.y = max(R.y, 0.05f);
    R = normalize(R);

    // 4. Smooth effective roughness (preserves distant gloss while suppressing sparkle noise)
    float baseRoughness = max(float(/*$(Variable:_WaterRoughness)*/), 0.04f);
    float effectiveRoughness = sqrt(saturate(baseRoughness * baseRoughness + 2.0f * filteredVariance));

    float f0Scalar = float(/*$(Variable:_WaterF0)*/);
    float3 F0 = float3(f0Scalar, f0Scalar, f0Scalar);

    // =========================================================================
    // PURE HDRI IBL PIPELINE (Physically Grounded, Energy-Conserving)
    // =========================================================================

    // 5. Sky IBL Reflection & Upper-Hemisphere Irradiance
    float3 envDiffuse = evalIBLDiffuse(DiffuseIBL, N, V, 0, /*$(Variable:EnvIntensity)*/);

    // Downwelling sky irradiance entering the water surface (upper hemisphere y >= 0)
    float3 downwellingIrradiance = evalIBLDiffuse(
        DiffuseIBL,
        float3(0.0f, 1.0f, 0.0f),
        V,
        0,
        /*$(Variable:EnvIntensity)*/
    );

    float2 scaleBias = EnvBRDFApprox(NdotV, effectiveRoughness);
    float3 envF = saturate(F0 * scaleBias.x + scaleBias.y);

    float mip = effectiveRoughness * 5.0f; // 6 mips -> max mip index 5
    float3 envSpecular = sampleEnvLevel(
        SpecularIBL,
        LinearWrap,
        R,
        /*$(Variable:EnvRotationY)*/,
        /*$(Variable:EnvIntensity)*/,
        mip
    ) * envF;

    // 6. Snell's-Law Refractive Depth, Energy-Conserving Caustics & Two-Way Volume Scattering
    float waveHeight = input.displacement.y;
    float waterDepth = max(0.25f, float(/*$(Variable:_Depth)*/) + waveHeight);

    float3 N_refract = normalize(float3(-totalSlope.x * 0.25f, 1.0f, -totalSlope.y * 0.25f));
    float3 T = refract(-V, N_refract, 0.75f);
    if (dot(T, T) < 1e-5f)
        T = normalize(float3(-V.x * 0.75f, -1.0f, -V.z * 0.75f));

    float opticalPath = waterDepth / max(-T.y, 0.15f);
    float2 seabedXZ = input.worldPos.xz + T.xz * opticalPath;

    // Spectral Beer-Lambert extinction (red absorbs fastest, blue penetrates deepest)
    float3 extinctionCoeff = float3(0.42f, 0.14f, 0.07f);
    float3 transmittance = exp(-extinctionCoeff * opticalPath);

    // Caustics redistribute downwelling irradiance (dimming troughs, brightening ridges)
    float causticDistRatio = dist / max(filterStartDist, 1.0f);
    float causticFilter = 1.0f / (1.0f + causticDistRatio * causticDistRatio);
    float caustics = ComputeProceduralCaustics(seabedXZ) * causticFilter * exp(-opticalPath * 0.35f);
    float causticMod = lerp(0.65f, 1.85f, caustics);

    // Draw a square around the area simulated with eWave
    float eWaveHalfSize = 0.5f * float(/*$(Variable:_EWaveSimSize)*/);
    float2 dBox = abs(input.baseXZ - /*$(Variable:_EWavePosition)*/) - eWaveHalfSize;
    float signedDistToEdge = length(max(dBox, 0.0f)) + min(max(dBox.x, dBox.y), 0.0f);

    float aa = max(fwidth(signedDistToEdge), 1e-4f);
    float lineHalfWidth = max(0.12f, aa * 1.25f);
    float edgeMask = 1.0f - smoothstep(lineHalfWidth - aa, lineHalfWidth + aa, abs(signedDistToEdge));

    float3 edgeAlbedo      = float3(1.0f, 0.25f, 0.10f);
    float3 sandAlbedo      = float3(0.40f, 0.37f, 0.29f); // Linear coastal sand reflectance
    float3 seabedAlbedo    = lerp(sandAlbedo, edgeAlbedo, edgeMask);
    float3 seabedLight     = seabedAlbedo * downwellingIrradiance * causticMod;
    float3 refractedBottom = seabedLight * transmittance;

    // Two-way radiative transfer (downwelling depth + upwelling view path)
    // Converges cleanly to seabedLight as depth -> 0, and deepWaterColor * downwellingIrradiance as depth -> inf
    float3 deepWaterColor         = lerp(/*$(Variable:_DeepWaterColor)*/, edgeAlbedo, edgeMask);
    float3 roundTripTransmittance = exp(-extinctionCoeff * (opticalPath + waterDepth));
    float3 volumeInscatter        = (1.0f - roundTripTransmittance) * deepWaterColor * downwellingIrradiance;

    // 7. Height-Driven Wave-Crest Subsurface Scattering (Single Transmitted Sky Lookup)
    float heightMin = float(/*$(Variable:_SSSHeightMin)*/);
    float heightMax = max(float(/*$(Variable:_SSSHeightMax)*/), heightMin + 1e-3f);
    float elevationMask = smoothstep(heightMin, heightMax, waveHeight);
    float crestMask = elevationMask * saturate(0.65f + 0.35f * length(totalSlope));

    float3 scatterColor = /*$(Variable:_ScatterColor)*/;
    float sssStrength   = float(/*$(Variable:_SSSStrength)*/);

    float3 sssRay = normalize(-V + N * 0.65f);
    sssRay.y = max(sssRay.y, 0.05f);
    sssRay = normalize(sssRay);

    float3 transmittedSky = sampleEnvLevel(
        SpecularIBL,
        LinearWrap,
        sssRay,
        /*$(Variable:EnvRotationY)*/,
        /*$(Variable:EnvIntensity)*/,
        3.5f
    );
    float3 crestSSS = scatterColor * crestMask * transmittedSky * sssStrength;

    // 8. Combine Transmitted Sub-Surface Radiance + Surface Reflections
    float3 underwaterTotal = (1.0f - envF) * (refractedBottom + volumeInscatter + crestSSS);
    float3 hdrColor = underwaterTotal + envSpecular;

    // =========================================================================
    // LEGACY ANALYTICAL SUN + OLD IBL PATH (preserved in if(false))
    // =========================================================================
    if (false)
    {
        float sunAzimuthRad   = radians(float(/*$(Variable:_SunAzimuth)*/));
        float sunElevationRad = radians(float(/*$(Variable:_SunElevation)*/));

        float cosElev = cos(sunElevationRad);
        float3 L_sun = normalize(float3(
            cosElev * sin(sunAzimuthRad),
            sin(sunElevationRad),
            cosElev * cos(sunAzimuthRad)
        ));

        float3 sunColor = float3(1.00f, 0.96f, 0.88f);
        float sunIntensity = float(/*$(Variable:_SunIntensity)*/);

        float sunAngularRadius = max(float(/*$(Variable:_SunAngularRadius)*/), 1e-4f);
        const float virtualSunDist = 10000.0f;
        float3 virtualSunPos = input.worldPos + L_sun * virtualSunDist;
        float sunRadius = virtualSunDist * sunAngularRadius;

        float3 areaLightPos;
        float sunRoughness = effectiveRoughness;
        float specScale;
        AreaLightSphere(virtualSunPos, cameraPos, input.worldPos, N,
                        sunRadius, areaLightPos, sunRoughness, specScale);

        float3 areaDl = areaLightPos - input.worldPos;
        LightingResult sunLight = ComputeLightingCheap(
            areaLightPos,
            cameraPos,
            sunColor,
            sunIntensity,
            dot(areaDl, areaDl),
            input.worldPos,
            N,
            float3(0.0f, 0.0f, 0.0f),
            0.0f,
            sunRoughness
        );

        float3 L_area = snormalize(areaDl);
        float3 V_s = snormalize(cameraPos - input.worldPos);
        float3 H_area = snormalize(V_s + L_area);
        float HdotV = dot(H_area, V_s);

        float3 F_water = FresnelWater(HdotV, F0);
        float3 F_cook  = max(fresnelSchlick(HdotV, float3(0.04f, 0.04f, 0.04f)), float3(1e-5f, 1e-5f, 1e-5f));
        float3 directSpecular = sunLight.specular * specScale * (F_water / F_cook);

        float3 L_water = refract(-L_sun, float3(0.0f, 1.0f, 0.0f), 0.75f);
        float2 causticXZ = seabedXZ - L_water.xz * (waterDepth / max(-L_water.y, 0.2f));
        float oldCaustics = ComputeProceduralCaustics(causticXZ) * causticFilter * exp(-opticalPath * 0.35f) * saturate(L_sun.y * 2.0f);

        float3 oldSeabedLight     = seabedAlbedo * (envDiffuse + sunColor * sunIntensity * 0.12f * (1.0f + oldCaustics));
        float3 oldRefractedBottom = oldSeabedLight * transmittance;

        float sunVolumeGlow      = 0.08f * sunIntensity * (0.4f + 0.6f * saturate(L_sun.y));
        float3 oldVolumeRadiance = deepWaterColor * (envDiffuse * 2.5f + sunColor * sunVolumeGlow);
        float3 oldVolumeInscatter = (1.0f - transmittance) * oldVolumeRadiance;

        float3 shDir = float3(
            dot(DiffuseIBL[3].rgb, float3(0.33f, 0.33f, 0.33f)),
            dot(DiffuseIBL[1].rgb, float3(0.33f, 0.33f, 0.33f)),
            dot(DiffuseIBL[2].rgb, float3(0.33f, 0.33f, 0.33f))
        );
        float3 L_sss = (dot(shDir, shDir) > 1e-6f) ? normalize(shDir) : L_sun;
        float3 sssLight = (sunIntensity > 0.0f) ? (sunColor * sunIntensity) : envDiffuse;

        float3 scatterDir = normalize(L_sss + N * 0.55f);
        float backLight   = pow(saturate(dot(V, -scatterDir)), 4.0f);
        float rimScatter  = saturate(dot(N, L_sss) * 0.5f + 0.5f) * pow(1.0f - NdotV, 2.0f);
        float3 oldCrestSSS = scatterColor * crestMask * (backLight + 0.25f * rimScatter) * sssLight * sssStrength;

        float3 oldUnderwaterTotal = (1.0f - envF) * (oldRefractedBottom + oldVolumeInscatter + oldCrestSSS);
        hdrColor = oldUnderwaterTotal + envSpecular + directSpecular;
    }
    //if (edgeMask < 0.5f)
    //    hdrColor.r = 0.5f + 0.5f * dot(N, V); // > 0.5 = facing camera, < 0.5 = facing away
    ret.colorTarget = float4(hdrColor, 1.0f);

    return ret;
}

/*
Shader Resources:
    Texture _OceanSlopeTextures (as SRV)
*/