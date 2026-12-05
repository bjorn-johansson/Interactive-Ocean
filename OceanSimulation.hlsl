// Unnamed technique, shader CSProgressJONSWAP
/*$(ShaderResources)*/

#define PONY_PI 3.14159265f
#define TWO_PONY_PI 6.28318531f

float2 ComplexMult(float2 a, float2 b) {
    return float2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}

// Rotates our spectrum through time.
// Think of it as a stack of papers with spectrumtextures on it, where this moves down the stack
float2 EulerFormula(float x) {
    return float2(cos(x), sin(x));
}


float FiniteDepthDispersion(float kMag)
{
    //min() is done to avoid doing more expensive tanh calculations when result is known to be very close to 1.
    return sqrt(/*$(Variable:_Gravity)*/ * kMag * tanh(min(kMag * /*$(Variable:_Depth)*/, 20))); 
}
float DeepwaterDispersion(float kMag)
{
    return sqrt(/*$(Variable:_Gravity)*/ * kMag);
}
float QuantizedDispersion(float kMag)
{
    //A quantized dispersion trick from tessendorfs paper, makes dispersion loop based on repeat time
	//avoids floating point issues as frametime becomes very high.
    float _RepeatTime = 100; //set random val for now, replace if actually used.
    float angularFreq = 2.0f * PONY_PI / _RepeatTime;
    float dispersion = floor(sqrt(/*$(Variable:_Gravity)*/ * kMag) / angularFreq) * angularFreq * /*$(Variable:iTimeDelta)*/;
    return dispersion;
}

/*$(_compute:CSProgressJONSWAP)*/(uint3 id: SV_DispatchThreadID)
{
    float halfN = /*$(Variable:_N)*/ / 2.0f;


    float layerSimulationSizes[4] = {
        float(/*$(Variable:SimulationSizeInMeters1)*/),
        float(/*$(Variable:SimulationSizeInMeters2)*/),
        float(/*$(Variable:SimulationSizeInMeters3)*/),
        float(/*$(Variable:SimulationSizeInMeters4)*/)
    };
    
	//TODO: Parallelize this to 3d dispatch
    //for (int i = 0; i < 4; ++i) {
        float4 initialSignal = _InitialSpectrumTextures[int3(id.xy, id.z)];

        float2 h0 = initialSignal.xy;
        float2 h0conj = initialSignal.zw;

        float2 k = (id.xy - halfN) * 2.0f * PONY_PI / float(layerSimulationSizes[id.z]);
        float kMag = length(k);
        float oneOverkMag = (kMag > 0.0001f) ? 1.0f / kMag : 1.0f;

        float dispersion = FiniteDepthDispersion(kMag);
        float phase = dispersion * /*$(Variable:iTime)*/;
        float2 exponent = float2(cos(phase), sin(phase));

        float2 hTilde = ComplexMult(h0, exponent) + ComplexMult(h0conj, float2(exponent.x, -exponent.y));
        float2 ih = float2(-hTilde.y, hTilde.x);

        // we need rotations in all 3 axes, only doing height will look off. Tessendorf covers this
        float2 displacementX = ih * k.x * oneOverkMag;
        float2 displacementY = hTilde;
        float2 displacementZ = ih * k.y * oneOverkMag;

        float2 displacementX_dx = -hTilde * k.x * k.x * oneOverkMag;
        float2 displacementY_dx = ih * k.x;
        float2 displacementZ_dx = -hTilde * k.x * k.y * oneOverkMag;

        //float2 displacementX_dx = -hTilde * k.x * k.y * oneOverkMag;
        //float2 displacementY_dx = ih * k.y;
        //float2 displacementZ_dx = -hTilde * k.x * k.y * oneOverkMag;

        float2 displacementY_dz = ih * k.y;
        float2 displacementZ_dz = -hTilde * k.y * k.y * oneOverkMag;
        // displacement in the x & z axes in frequency domain
        float2 hTildeDisplacementX = float2(displacementX.x - displacementZ.y, displacementX.y + displacementZ.x);
        float2 hTildeDisplacementZ = float2(displacementY.x - displacementZ_dx.y, displacementY.y + displacementZ_dx.x);
        // slopes are derivatives of the displacement
        float2 hTildeSlopeX = float2(displacementY_dx.x - displacementY_dz.y, displacementY_dx.y + displacementY_dz.x);
        float2 hTildeSlopeZ = float2(displacementX_dx.x - displacementZ_dz.y, displacementX_dx.y + displacementZ_dz.x);
        _SpectrumTextures[int3(id.xy, id.z * 2)] = float4(hTildeDisplacementX, hTildeDisplacementZ);
        _SpectrumTextures[int3(id.xy, id.z * 2 + 1)] = float4(hTildeSlopeX, hTildeSlopeZ);
    //}
}

/*
Shader Resources:
    Texture _InitialSpectrumTextures (as SRV)
    Texture _SpectrumTextures (as UAV)
*/
