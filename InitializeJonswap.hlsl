// Unnamed technique, shader InitializeJonswap
/*$(ShaderResources)*/

#define _N /*$(Variable:_N)*/
#define _SeedModifier /*$(Variable:_SeedModifier)*/

#define _LowCutoff /*$(Variable:_LowCutoff)*/
#define _HighCutoff /*$(Variable:_HighCutoff)*/
#define _Gravity /*$(Variable:_Gravity)*/
#define _Depth /*$(Variable:_Depth)*/

#define PI 3.14159265f

//Normalized PCG hash by Jarczynski and Olano, found in Stefan Gustavsons pre-production part of Noise is Beautiful
float Hash(uint seed) 
{
    uint state = seed * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    uint result = ((word >> 22u) ^ word);
    return (result & uint(0x7fffffffU)) / float(0x7fffffff); //normalize to [0-1)
}

//Box-Muller transform to change to a normal distribution
float2 UniformToGaussian(float u1, float u2)
{
    float radius = sqrt(-2.0f * log(max(u1, 1e-7f)));
    float angle = 2.0f * PI * u2;
    return float2(radius * cos(angle), radius * sin(angle));
}

float Dispersion(float fWaveLength)
{
    return sqrt(_Gravity * fWaveLength * tanh(min(fWaveLength * _Depth, 20))); //min() is done to avoid doing more expensive tanh calculations when result is known to be very close to 1.
}

float DispersionDerivative(float fWaveLength, float omega) 
{
    float th = tanh(min(fWaveLength * _Depth, 20));
    float ch2 = cosh(fWaveLength * _Depth);
    ch2 *= ch2;
    return _Gravity / (2 * omega) * (_Depth * fWaveLength / ch2 + th);
}

//----------------------- code for horizontal movement taken from Acerola ----------------------------------------------
float NormalizationFactor(float sp) 
{
    float s2 = sp * sp;
    float s3 = s2 * sp;
    float s4 = s3 * sp;
    if (sp < 5) return -0.000564f * s4 + 0.00776f * s3 - 0.044f * s2 + 0.192f * sp + 0.163f;
    else return -4.80e-08f * s4 + 1.07e-05f * s3 - 9.53e-04f * s2 + 5.90e-02f * sp + 3.93e-01f;
}

float Cosine2s(float theta, float sp) 
{
    return NormalizationFactor(sp) * pow(abs(cos(0.5f * theta)), 2.0f * sp);
}

float SpreadPower(float omega, float peakOmega) 
{
    if (omega > peakOmega)
    return 9.77f * pow(abs(omega / peakOmega), -2.5f);
    else
    return 6.97f * pow(abs(omega / peakOmega), 5.0f);
}

float DirectionSpectrum(float theta, float omega, Struct_Spectrum spectrum) 
{
    float sp = SpreadPower(omega, spectrum.peakOmega) + 16 * tanh(min(omega / spectrum.peakOmega, 20)) * spectrum.swell * spectrum.swell;
    return lerp(2.0f / PI * cos(theta) * cos(theta), Cosine2s(theta - spectrum.angle, sp), spectrum.spreadBlend);
}
//JONSWAP assumes infinite depth, this corrects that. The algorithm is well explained in this paper https://ltu.diva-portal.org/smash/get/diva2:1009103/FULLTEXT01 (page 7)
float TMACorrection(float omega) 
{
    float omegaH = omega * sqrt(_Depth / _Gravity);
    if (omegaH <= 1.0f)
    return 0.5f * omegaH * omegaH;
    if (omegaH < 2.0f)
    return 1.0f - 0.5f * (2.0f - omegaH) * (2.0f - omegaH);

    return 1.0f;
}
//------------------------ back to my code -----------------------------------------------------------------------------

// follows this formula https://wikiwaves.org/Ocean-Wave_Spectra
float JONSWAP(float omega, Struct_Spectrum spectrum)
{
    float sigma = 0.07f;
    if(omega > spectrum.peakOmega)
        sigma = 0.09f;
    
    float r = exp(-(omega - spectrum.peakOmega) * (omega - spectrum.peakOmega) 
            / (2.0f * sigma * sigma * spectrum.peakOmega * spectrum.peakOmega));
    
    float oneOverOmega5 = 1.0f / omega; 
    oneOverOmega5 *= oneOverOmega5 * oneOverOmega5 * oneOverOmega5 * oneOverOmega5;
    float peakOmegaOverOmega4 = spectrum.peakOmega / omega; 
    peakOmegaOverOmega4 *= peakOmegaOverOmega4 * peakOmegaOverOmega4 * peakOmegaOverOmega4;
    
    return TMACorrection(omega) 
            * spectrum.alpha * _Gravity * _Gravity * oneOverOmega5 
            * exp(-1.25f * peakOmegaOverOmega4) 
            * pow(abs(spectrum.gamma), r);
}

float LowPassFilter(float fWaveLength, Struct_Spectrum spectrum) 
{
    return exp(-spectrum.fadeSmallWaves * spectrum.fadeSmallWaves * fWaveLength * fWaveLength);
}

/*$(_compute:CSInitializeJONSWAP)*/(uint3 DTid : SV_DispatchThreadID)
{
    int2 id = DTid.xy;
    uint seed = id.x + _N * id.y + _N;
    seed += _SeedModifier;

    float halfN = float(_N) / 2.0f; //half grid side

    float layerSimulationSizes[4] = {
        float(/*$(Variable:SimulationSizeInMeters1)*/),
        float(/*$(Variable:SimulationSizeInMeters2)*/),
        float(/*$(Variable:SimulationSizeInMeters3)*/),
        float(/*$(Variable:SimulationSizeInMeters4)*/)
    };

    for (int i = 0; i < 4; ++i){
        seed += i + uint(Hash(seed) * 10.f);

        float fWaveDelta = 2.0f * PI / float(layerSimulationSizes[i]); // change to array      // Frequency step size
        float2 fWave = (id.xy - halfN) * fWaveDelta;         // Wave vector in frequency domain
        float fWaveLength = length(fWave);                   // Wave magnitude

        //is wave within allowed range
        if (_LowCutoff < fWaveLength && fWaveLength < _HighCutoff)
        {
            float fAngle = atan2(fWave.x, fWave.y);
            float omega = Dispersion(fWaveLength);
            float omegaDerivative = DispersionDerivative(fWaveLength, omega); 
            
            //create spectrum
            float spectrum = JONSWAP(omega, _Spectra[i])
                * DirectionSpectrum(fAngle, omega, _Spectra[i])
                * LowPassFilter(fWaveLength, _Spectra[i]);
            
            //generate 2 random gaussian vectors to avoid having real and imaginary parts dependent on eachother
            float2 randomGaussian1 = UniformToGaussian(Hash(seed), Hash(seed * 2));
            float2 randomGaussian2 = UniformToGaussian(Hash(seed * 3), Hash(seed * 4));
            float2 gauss = float2(randomGaussian2.x, randomGaussian1.y);
            
            //write to texture
            float2 wave = float2(gauss * sqrt(2.0f * spectrum * abs(omegaDerivative) / fWaveLength * fWaveDelta * fWaveDelta));

            _InitialSpectrumTextures[int3(id.xy, i)] = float4(wave, 0.0, 0.0);
        }
        else {
            _InitialSpectrumTextures[int3(id.xy, i)] = float4(0.0, 0.0, 1.0, 0.0);
        }
    }
}

/*$(_compute:CSPackConjugates)*/(uint3 DTid : SV_DispatchThreadID)
{
    uint2 id = DTid.xy;
    uint halfN = _N / 2;
    if (id.x >= _N || id.y > halfN) return;
    // On the middle and 0 rows, only process the left half (plus center) to avoid race conditions
    if ((id.y == 0 || id.y == halfN) && id.x > halfN) return;

    uint2 conjXY = uint2((_N - id.x) % _N, (_N - id.y) % _N);

    for (int i = 0; i < 4; ++i)
    {
        float2 h0 = _InitialSpectrumTextures[uint3(id, i)].rg;
        float2 h0conj = _InitialSpectrumTextures[uint3(conjXY, i)].rg;

        float mult = /*$(Variable:SpectrumDebugMultiplier)*/;
        _InitialSpectrumTextures[uint3(id, i)] = float4(h0, h0conj.x, -h0conj.y) * mult;

        if (any(id != conjXY))
        {
            _InitialSpectrumTextures[uint3(conjXY, i)] = float4(h0conj, h0.x, -h0.y) * mult;
        }
    }
}

/*
Shader Resources:
    Texture3D _InitialSpectrumTextures (as UAV)
    Buffer _Spectra (as UAV)
*/