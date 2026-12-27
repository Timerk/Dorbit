#pragma once

// Engine-independent Waymark motion. Positions and speeds use Unreal centimetres.
#include <cmath>
#include <cstdint>

namespace DorbitFlight
{
struct Vector
{
    double x, y, z;
    Vector operator+(Vector b) const { return {x + b.x, y + b.y, z + b.z}; }
    Vector operator-(Vector b) const { return {x - b.x, y - b.y, z - b.z}; }
    Vector operator*(double k) const { return {x * k, y * k, z * k}; }
    double dot(Vector b) const { return x * b.x + y * b.y + z * b.z; }
    double squared() const { return dot(*this); }
    Vector limited(double limit) const
    {
        return squared() > limit * limit ? *this * (limit / std::sqrt(squared())) : *this;
    }
};

inline Vector step(float seconds, Vector velocity, Vector thrust, bool shift,
                   float& energy, bool& boosting, bool& recharging)
{
    const Vector command = thrust.limited(1.);
    if (energy >= 15.f) recharging = false;
    boosting = shift && command.squared() > .01 && !recharging && energy > 0.f;
    energy = std::fmax(0.f, std::fmin(100.f, energy + (boosting ? -28.f : 18.f) * seconds));
    if (energy == 0.f) recharging = true;
    const Vector desired = command * (boosting ? 8300. : 4100.);
    const double rate = velocity.dot(desired) < 0. ? 8000. :
        (desired.squared() < velocity.squared() ? 6000. : 4000.);
    const Vector next = velocity + (desired - velocity).limited(rate * seconds);
    return next.limited(std::sqrt(velocity.squared()) + 4000. * seconds);
}

// Fixed records for the two little-endian x86-64 targets. TCP may split any record.
constexpr std::uint32_t Version = 0x01425244; // DRB, protocol 1
constexpr int Capacity = 10;
struct Input
{
    std::uint32_t version = Version;
    std::int8_t forward = 0, right = 0, up = 0;
    std::uint8_t boost = 0;
    float yaw = 0, pitch = 0;

    bool valid() const
    {
        return version == Version && forward >= -1 && forward <= 1 && right >= -1 && right <= 1 &&
            up >= -1 && up <= 1 && boost <= 1 && std::abs(yaw) <= 180.f && std::abs(pitch) <= 85.f;
    }
};

struct Ship
{
    std::uint32_t id = 0; // zero denotes an unused slot
    float x = 0, y = 0, z = 0, yaw = 0, pitch = 0;
    float vx = 0, vy = 0, vz = 0, energy = 0;
    std::uint32_t boost = 0, recharging = 0;
};

struct Snapshot
{
    std::uint32_t version = Version;
    std::uint32_t owner = 0;
    Ship ships[Capacity]{};
};
static_assert(sizeof(Input) == 16 && sizeof(Ship) == 48 && sizeof(Snapshot) == 488);
}
