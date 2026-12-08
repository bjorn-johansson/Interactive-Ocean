//some functions and vars used in eWave
#ifndef eWaveInclude
#define eWaveInclude

#ifndef PONY_PI
    #define PONY_PI 3.14159265f
#endif
#ifndef TWO_PONY_PI
    #define TWO_PONY_PI 6.28318531f
#endif

//======================
// eWave FFT STUFF
//======================

//change these if the sim resolution of eWave is changed
static const uint SIZE = 1024;
static const uint LOG2_SIZE = 10;

float2 ComplexMult(float2 a, float2 b) {
    return float2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}

// Rotates our spectrum through time.
// Think of it as a stack of papers with spectrumtextures on it, where this moves down the stack
float2 EulerFormula(float x) {
    return float2(cos(x), sin(x));
}

void ButterflyValues(uint step, uint index, out uint2 indicies, out float2 twiddle) {
    uint b = SIZE >> (step + 1);        // Stride for this stage
    uint groupOffset = (index / b) * b; // Offset for this butterfly group
    uint i = (groupOffset + index) % SIZE;
    twiddle.x = cos(-TWO_PONY_PI / SIZE * groupOffset);
    twiddle.y = sin(-TWO_PONY_PI / SIZE * groupOffset);

    indicies = uint2(i, i + b);
}

void ButterflyValuesInverse(uint step, uint index, out uint2 indicies, out float2 twiddle) {
    uint b = SIZE >> (step + 1);        // Stride for this stage
    uint groupOffset = (index / b) * b; // Offset for this butterfly group
    uint i = (groupOffset + index) % SIZE;
    twiddle.x = cos(-TWO_PONY_PI / SIZE * groupOffset);
    twiddle.y = sin(-TWO_PONY_PI / SIZE * groupOffset);

    // invert twiddle.y to invert the fourier transform.
	twiddle.y = -twiddle.y;
    indicies = uint2(i, i + b);
}

//=======================
// eWave Spectral stuff
//=======================

float FiniteDepthDispersion(float kMag, float gravity, float depth)
{
    //min() is done to avoid doing more expensive tanh calculations when result is known to be very close to 1.
    return sqrt(gravity * kMag * tanh(min(kMag * depth, 20))); 
}
float DeepwaterDispersion(float kMag, float gravity)
{
    return sqrt(gravity * kMag);
}
float QuantizedDispersion(float kMag, float gravity, float dt)
{
    //A quantized dispersion trick from tessendorfs paper, makes dispersion loop based on repeat time
	//avoids floating point issues as frametime becomes very high.
    float _RepeatTime = 100; //set random val for now, replace if actually used.
    float angularFreq = 2.0f * PONY_PI / _RepeatTime;
    float dispersion = floor(sqrt(gravity * kMag) / angularFreq) * angularFreq * dt;
    return dispersion;
}

//=======================
// eWave Spatial stuff
//=======================

float getBoundaryScalar(const float2 simUV, const float taperRegionWidth, const float alpha) 
{
    float Tx = min(min(simUV.x, abs(simUV.x - 1.f)) / taperRegionWidth, 1.f);
    float Ty = min(min(simUV.y, abs(simUV.y - 1.f)) / taperRegionWidth, 1.f);
    return pow(Tx * Ty, alpha);
}

#endif
