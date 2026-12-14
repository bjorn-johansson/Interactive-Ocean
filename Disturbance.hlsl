// Unnamed technique, shader CSComputeDisturbance
/*$(ShaderResources)*/

//based on Tessendorfs eWave implementation described in https://jtessen.people.clemson.edu/reports/papers_files/simdoc.pdf

#include "eWave.hlsli"




/*

TODO:
fix dt usage
consider if horizontal disp is worth it.
consider if normals should be FFTd, they seem pretty meh.
might be an artifact of the texture resolution rather than forward diff though

*/



float getAmbientOceanSim(sampler Sampler, float2 worldXZ)
{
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

    float hA = 0.f;

    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (!useLayer[i])
            continue;

        float2 uv = worldXZ / layerSimulationSizes[i];
        float w   = (float(i) + 0.5f) / 4.0f;
        hA += _OceanDisplacementTextures.SampleLevel(Sampler, float3(uv, w), 0).y;
    }
    return hA;
}

bool screenToWaterXZ(float2 mousePx, float2 resolution, float4x4 invViewProj, float waterY, out float2 outXZ)
{
    float2 ndc = (mousePx / resolution) * 2.0f - 1.0f;
    ndc.y = -ndc.y;

    float4 nearW = mul(float4(ndc, 0.0f, 1.0f), invViewProj);
    float4 farW  = mul(float4(ndc, 1.0f, 1.0f), invViewProj);
    nearW.xyz /= nearW.w;
    farW.xyz  /= farW.w;

    float3 rayOrigin = nearW.xyz;
    float3 rayDir    = normalize(farW.xyz - nearW.xyz);

    if (abs(rayDir.y) < 1e-4f)
    {
        outXZ = 0.0f;
        return false;
    }

    float t = (waterY - rayOrigin.y) / rayDir.y;
    outXZ = rayOrigin.xz + rayDir.xz * t;
    return (t > 0.0f);
}

void applyMouseDisturbance(float2 worldXZ, float O, float dt, float eWaveSimSize, inout float2 prevUV, inout float Sh, inout float Sv)
{
    float4 mouseCurr = /*$(Variable:MouseState)*/;
    float4 mousePrev = /*$(Variable:MouseStateLastFrame)*/;
    if (mouseCurr.z <= 0.5f && mouseCurr.w <= 0.5f)
        return;

    float2 viewport = /*$(Variable:RenderTargetResolution)*/.xy;
    float4x4 invVP  = /*$(Variable:InvViewProjMtx)*/;
    float radius    = max(float(/*$(Variable:_BrushRadius)*/), 0.05f);
    float strength  = float(/*$(Variable:_BrushStrength)*/);
    float safeDt    = max(dt, 1e-4f);

    float2 currXZ;
    if (!screenToWaterXZ(mouseCurr.xy, viewport, invVP, 0.0f, currXZ))
        return;

    float2 rel = worldXZ - currXZ;
    float r2   = dot(rel, rel) / (radius * radius);
    if (r2 > 6.0f)
        return;

    // Left-click (rising edge): smooth hemispherical impulse
    if (mouseCurr.z > 0.5f && mousePrev.z <= 0.5f && r2 < 1.0f)
    {
        float r    = sqrt(r2);
        float dome = sqrt(max(0.0f, 1.0f - r2)) * smoothstep(1.0f, 0.75f, r);
        Sv -= (strength / safeDt) * dome * O;
    }

    // Right-click: directional buildup + rotational swirl & central funnel
    if (mouseCurr.w > 0.5f)
    {
        float falloff  = exp(-r2) * O;
        float speedMag = 0.0f;

        if (mousePrev.w > 0.5f)
        {
            float2 prevXZ;
            if (screenToWaterXZ(mousePrev.xy, viewport, invVP, 0.0f, prevXZ))
            {
                float2 dragDelta = currXZ - prevXZ;
                float dragLen = length(dragDelta);
                if (dragLen > 1e-5f)
                {
                    float maxDrag = radius * 1.5f;
                    if (dragLen > maxDrag)
                        dragDelta *= maxDrag / dragLen;

                    // 1. Linear drag of existing wave state
                    prevUV -= (dragDelta * falloff) / eWaveSimSize;

                    // 2. Directional bow wave buildup ahead of cursor
                    float2 dragVel = dragDelta / safeDt;
                    speedMag = length(dragVel);
                    Sv += strength * (dot(rel, dragVel) / radius) * falloff;
                }
            }
        }

        // 3. Tangential swirl advection + central whirlpool depression
        float2 tangent = float2(-rel.y, rel.x);
        float swirlRate = (2.5f + min(speedMag / radius, 4.0f)) * safeDt;
        prevUV -= (tangent * swirlRate * falloff) / eWaveSimSize;

        float funnel = exp(-r2 * 2.5f) * O;
        Sh -= strength * 0.08f * (0.35f + min(speedMag / radius, 2.0f)) * funnel;
    }
}



/*$(_compute:CSAddDisturbance)*/(uint3 DTid : SV_DispatchThreadID)
{

	float eWaveSimSize = float(/*$(Variable:_EWaveSimSize)*/);
    float dt = float(/*$(Variable:iTimeDelta)*/);
	//dt = min(dt, 0.0333f); //could explode if frametime is huge, but probably wont.


    // Map texel center [0, 1] to world XZ centered at origin
    uint2 res = /*$(Variable:_EWaveResolution)*/;
	float2 simUV = (float2(DTid.xy) + 0.5f) / float2(res);
    float2 worldXZ = (simUV - 0.5f) * eWaveSimSize + /*$(Variable:_EWavePosition)*/;

    // Reproject into previous frame's window UV
    float2 prevUV = simUV + (/*$(Variable:_EWavePosition)*/ - _PrevPos[0]) / eWaveSimSize;
    const float O = saturate(_OcclusionMap.SampleLevel(LinearClamp, simUV, 0).x);

    //eq 75, sources, could potentially use a separate map from occluders.
    float Sh = (1.0f - O) * float(/*$(Variable:_OcclusionMapSourceScalar)*/);

    //TODO: add in impulses and general drift here
    float Sv = 0.f;
    applyMouseDisturbance(worldXZ, O, dt, eWaveSimSize, prevUV, Sh, Sv);

    bool inBounds = all(prevUV >= 0.0f) && all(prevUV <= 1.0f);
    float2 hv = inBounds ? _EWaveStateTexture.SampleLevel(LinearClamp, prevUV, 0).xy : 0.0f;
    if(/*$(Variable:ResetEwave)*/)
        hv *= 0;

    float height   = hv.x;
    float velocity = hv.y;

    //eq 74, Suppress existing eWave stuff inside occluded areas
    height *= O;
    velocity *= O;

    //dampening scheme (eq 72 & 73)
    if(/*$(Variable:_ApplyRelaxationTime)*/)
    {
        float tau = /*$(Variable:_EWaveRelaxationTime)*/;
        tau = max(tau, 0.0001f);
        float tauExp = exp(-dt/tau);
        height = height * tauExp + tau * Sh * (1 - tauExp);
        velocity = velocity * tauExp + tau * Sv * (1 - tauExp);
    }
    else
    {
        height += Sh * dt;
        velocity += Sv * dt;
    }
       
    
    //eq 77 have ambient waves propagate back out of obstruction
    float hA = getAmbientOceanSim(LinearWrap, worldXZ);
    height -= hA * (1 - O);

    float trim = getBoundaryScalar(simUV, 0.05f, 0.05f);    
    height *= trim;
    velocity *= trim;

    _DisturbanceTexture[DTid.xy] = float2(height, velocity);
}

/*
Shader Resources:
	Texture _DisturbanceTexture (as UAV)
    Texture _EWaveStateTexture (as SRV)
	Texture _OcclusionMap (as SRV)
	Texture _OceanDisplacementTextures (as SRV)
    Buffer _PrevPos (as SRV)
*/
