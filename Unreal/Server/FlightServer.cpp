// Map One flight authority for private development sessions on Linux x86-64.
#include "../Source/Dorbit/FlightCore.h"
#include <arpa/inet.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>

namespace
{
using namespace DorbitFlight;
constexpr int TicksPerSecond = 20;
constexpr int TickNs = 1000000000 / TicksPerSecond;
constexpr double Radians = 3.141592653589793 / 180.;

struct Collider
{
    Vector position, extent;
    double radius;
};
Collider world[1024]{};
int count = 0;

bool loadWorld(const char* path)
{
    FILE* file = std::fopen(path, "r");
    if (!file) return false;
    bool ok = std::fscanf(file, "MapOne1 %d", &count) == 1 && count > 0 && count <= 1024;
    for (int i = 0; ok && i < count; ++i)
    {
        auto& c = world[i];
        ok = std::fscanf(file, "%lf %lf %lf %lf %lf %lf %lf", &c.position.x, &c.position.y,
            &c.position.z, &c.extent.x, &c.extent.y, &c.extent.z, &c.radius) == 7;
    }
    std::fclose(file);
    return ok;
}

double clamp(double x, double limit)
{
    return std::fmax(-limit, std::fmin(x, limit));
}

// Each 60 Hz substep travels at most 139 cm, less than the pilot radius.
void move(Vector& position, Vector& velocity)
{
    position = position + velocity * (1. / 60.);
    for (int i = 0; i < count; ++i)
    {
        const auto& c = world[i];
        const Vector d = position - c.position;
        const Vector closest{clamp(d.x, c.extent.x), clamp(d.y, c.extent.y), clamp(d.z, c.extent.z)};
        const Vector gap = d - closest;
        const double radius = 220. + c.radius;
        if (gap.squared() >= radius * radius || gap.squared() == 0.) continue;
        const Vector normal = gap * (1. / std::sqrt(gap.squared()));
        position = c.position + closest + normal * radius;
        velocity = velocity - normal * std::fmin(0., velocity.dot(normal));
    }
}

struct Pilot
{
    int socket = -1;
    std::uint32_t id = 0;
    Input partial{}, input{};
    std::size_t filled = 0;
    int idle = 0;
    bool joined = false;
    Vector position{}, velocity{};
    float energy = 100.f;
    bool boost = false, recharging = false;
    double yaw = 0., pitch = 0.;
    Snapshot output{};
    std::size_t sent = sizeof(Snapshot);

    void leave()
    {
        std::printf("Pilot %u left\n", id);
        close(socket);
        *this = Pilot{};
    }

    bool receive()
    {
        // Bound each peer's work per tick. New input replaces the last command.
        if (++idle > (joined ? 15 : 60) * TicksPerSecond) return false;
        for (int i = 0; i < 8; ++i)
        {
            const auto n = recv(socket, reinterpret_cast<char*>(&partial) + filled, sizeof(Input) - filled, 0);
            if (n < 0) return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR;
            if (n == 0) return false;
            filled += n;
            if (filled != sizeof(Input)) continue;
            if (!partial.valid()) return false;
            input = partial;
            joined = true;
            idle = 0;
            filled = 0;
        }
        return true;
    }

    Ship simulate()
    {
        yaw = std::remainder(yaw + clamp(std::remainder(input.yaw - yaw, 360.), 720. / TicksPerSecond), 360.);
        pitch += clamp(input.pitch - pitch, 720. / TicksPerSecond);
        const double cy = std::cos(yaw * Radians), sy = std::sin(yaw * Radians);
        const double cp = std::cos(pitch * Radians), sp = std::sin(pitch * Radians);
        const double horizontal = cp * input.forward - sp * input.up;
        const Vector thrust = idle >= 6 ? Vector{} : Vector{cy * horizontal - sy * input.right,
            sy * horizontal + cy * input.right, sp * input.forward + cp * input.up};
        for (int i = 0; i < 3; ++i)
        {
            velocity = step(1.f / 60.f, velocity, thrust, input.boost, energy, boost, recharging);
            move(position, velocity);
        }
        return {id, float(position.x), float(position.y), float(position.z), float(yaw), float(pitch),
            float(velocity.x), float(velocity.y), float(velocity.z), energy, boost, recharging};
    }

    bool publish(const Snapshot& snapshot)
    {
        // Finish a partial write before replacing it. Never queue stale world states.
        if (sent == sizeof(output))
        {
            output = snapshot;
            output.owner = id;
            sent = 0;
        }
        const auto n = send(socket, reinterpret_cast<const char*>(&output) + sent,
            sizeof(output) - sent, MSG_NOSIGNAL);
        if (n < 0) return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR;
        sent += n;
        return n > 0;
    }
};

Pilot pilots[Capacity];
std::uint32_t nextId = 1;

void acceptPilot(int listener)
{
    const int peer = accept4(listener, nullptr, nullptr, SOCK_NONBLOCK | SOCK_CLOEXEC);
    if (peer < 0) return;
    for (int i = 0; i < Capacity; ++i)
    {
        auto& pilot = pilots[i];
        if (pilot.socket >= 0) continue;
        const int yes = 1;
        setsockopt(peer, IPPROTO_TCP, TCP_NODELAY, &yes, sizeof(yes));
        pilot.id = nextId++;
        if (!nextId) ++nextId;
        pilot.socket = peer;
        // Spawn the first pair side by side, in view of both chase cameras.
        pilot.position = {0., i % 2 * 480., i / 2 * 800.};
        std::printf("Pilot %u connected\n", pilot.id);
        return;
    }
    close(peer);
}

void tick(int listener)
{
    acceptPilot(listener);
    Snapshot snapshot{};
    for (int i = 0; i < Capacity; ++i)
    {
        auto& pilot = pilots[i];
        if (pilot.socket < 0) continue;
        if (!pilot.receive()) pilot.leave();
        else if (pilot.joined) snapshot.ships[i] = pilot.simulate();
    }
    for (auto& pilot : pilots)
        if (pilot.joined && !pilot.publish(snapshot)) pilot.leave();
}
}

int main(int argc, char** argv)
{
    const char* host = "127.0.0.1";
    const char* map = "map1.colliders";
    long port = 7777;
    for (int i = 1; i < argc; i += 2)
    {
        if (i + 1 == argc) return 2;
        if (!std::strcmp(argv[i], "--bind")) host = argv[i+1];
        else if (!std::strcmp(argv[i], "--map")) map = argv[i+1];
        else if (!std::strcmp(argv[i], "--port"))
        {
            char* end = nullptr;
            port = std::strtol(argv[i+1], &end, 10);
            if (*end || port < 1 || port > 65535) return 2;
        }
        else return 2;
    }
    if (!loadWorld(map))
    {
        std::fprintf(stderr, "Missing or invalid Map One collision file %s\n", map);
        return 1;
    }
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    if (inet_pton(AF_INET, host, &address.sin_addr) != 1) return 2;
    const int listener = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    const int yes = 1;
    if (listener < 0 || setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes)) ||
        bind(listener, reinterpret_cast<sockaddr*>(&address), sizeof(address)) || listen(listener, Capacity))
    {
        std::perror("DorbitServer");
        return 1;
    }
    std::setvbuf(stdout, nullptr, _IOLBF, 0);
    std::printf("DORBIT_SERVER_READY %s:%ld %d colliders\n", host, port, count);
    timespec deadline{};
    clock_gettime(CLOCK_MONOTONIC, &deadline);
    for (;;)
    {
        tick(listener);
        deadline.tv_nsec += TickNs;
        if (deadline.tv_nsec >= 1000000000) { ++deadline.tv_sec; deadline.tv_nsec -= 1000000000; }
        timespec now{};
        clock_gettime(CLOCK_MONOTONIC, &now);
        if (now.tv_sec > deadline.tv_sec || (now.tv_sec == deadline.tv_sec && now.tv_nsec > deadline.tv_nsec))
            deadline = now;
        while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &deadline, nullptr) == EINTR) {}
    }
}
