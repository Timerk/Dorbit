#include "FlightPilot.h"
#include "FlightSector.h"

#if WITH_DEV_AUTOMATION_TESTS
#include "FlightLink.h"
#include "Misc/AutomationTest.h"

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FFlightWingmanTest, "Dorbit.Flight.Wingman",
    EAutomationTestFlags::EditorContext | EAutomationTestFlags::ClientContext |
    EAutomationTestFlags::CommandletContext | EAutomationTestFlags::ProductFilter)

bool FFlightWingmanTest::RunTest(const FString& Parameters)
{
    DorbitFlight::Snapshot State;
    State.owner = State.ships[0].id = 1;
    auto& Leader = State.ships[1];
    Leader.id = 2;
    Leader.y = 480;
    const auto Idle = FFlightLink::Follow(State);
    TestTrue(TEXT("Waits in formation"), !Idle.forward && !Idle.right && !Idle.up && !Idle.boost);
    Leader.x = 2000;
    auto Command = FFlightLink::Follow(State);
    TestTrue(TEXT("Closes gap through boost"), Command.valid() && Command.forward == 1 && Command.boost);
    Leader.x = -480;
    Leader.y = 0;
    Leader.yaw = 90;
    Leader.vy = 4100;
    State.ships[0].vy = 4100;
    Command = FFlightLink::Follow(State);
    TestTrue(TEXT("Tracks turned leader"), Command.yaw == 90 && Command.forward == 1 && !Command.right);
    Leader.id = 0;
    Command = FFlightLink::Follow(State);
    TestTrue(TEXT("Stops on disconnect"), !Command.forward && !Command.right && !Command.up && !Command.boost);
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FMapOnePlacementTest, "Dorbit.Flight.MapOne",
    EAutomationTestFlags::EditorContext | EAutomationTestFlags::ClientContext |
    EAutomationTestFlags::CommandletContext | EAutomationTestFlags::ProductFilter)

bool FMapOnePlacementTest::RunTest(const FString& Parameters)
{
    TestTrue(TEXT("Godot launch pose is the Unreal origin"), AFlightSector::MapPoint({0,0,45}).IsZero());
    TestTrue(TEXT("Approach to station"), AFlightSector::MapPoint({-38,-8,0}).Equals({4500,-3800,-800}));
    TestTrue(TEXT("M2 gate sits 945 m ahead and 120 m up"), AFlightSector::MapPoint({0,120,-900}).Equals({94500,0,12000}));
    TestTrue(TEXT("Aegis Array sits right of the hunting lane"),
        AFlightSector::MapPoint({1800,350,-1850}).Equals({189500,180000,35000}));
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FWaymarkDriveTest, "Dorbit.Flight.Waymark",
    EAutomationTestFlags::EditorContext | EAutomationTestFlags::ClientContext |
    EAutomationTestFlags::CommandletContext | EAutomationTestFlags::ProductFilter)

bool FWaymarkDriveTest::RunTest(const FString& Parameters)
{
    FWaymarkDrive Drive;
    Drive.Step(0.5f, FVector::ForwardVector, false);
    TestTrue(TEXT("Launch at 40 m/s squared"), Drive.Velocity.Equals(FVector(2000, 0, 0)));
    Drive.Step(1.f, FVector::ForwardVector, false);
    TestTrue(TEXT("Cruise at 41 m/s"), Drive.Velocity.Equals(FVector(4100, 0, 0)));
    Drive.Step(0.25f, -FVector::ForwardVector, false);
    TestTrue(TEXT("Counter-thrust at 80 m/s squared"), Drive.Velocity.Equals(FVector(2100, 0, 0)));
    Drive.Step(0.25f, FVector::ZeroVector, true);
    TestTrue(TEXT("Release brakes at 60 m/s squared"), Drive.Velocity.Equals(FVector(600, 0, 0)));
    TestFalse(TEXT("Shift alone consumes no boost"), Drive.bBoost);
    Drive.Step(0.25f, FVector::ZeroVector, false);
    TestTrue(TEXT("Braking stops without reversing"), Drive.Velocity.IsZero());
    Drive.Step(2.5f, FVector(1, 1, 1), true);
    TestTrue(TEXT("Diagonal boost capped at 83 m/s"), FMath::IsNearlyEqual(Drive.Velocity.Size(), 8300.0, 0.01));
    TestEqual(TEXT("Boost drains 28 per second"), Drive.Energy, 30.f);
    Drive.Step(1.f, FVector::ZeroVector, false);
    TestEqual(TEXT("Boost restores 18 per second"), Drive.Energy, 48.f);
    Drive.Step(2.f, FVector::ForwardVector, true);
    TestEqual(TEXT("Boost drains completely"), Drive.Energy, 0.f);
    for (int32 Frame = 0; Frame < 50; ++Frame)
    {
        Drive.Step(1.f / 60.f, FVector::ForwardVector, true);
        TestFalse(TEXT("Depleted boost stays off until 15 percent"), Drive.bBoost);
    }
    Drive.Step(.02f, FVector::ForwardVector, true);
    Drive.Step(.02f, FVector::ForwardVector, true);
    TestTrue(TEXT("Holding Shift resumes boost after recharge"), Drive.bBoost);
    return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FSentinelCombatTest, "Dorbit.Flight.Sentinel",
    EAutomationTestFlags::EditorContext | EAutomationTestFlags::ClientContext |
    EAutomationTestFlags::CommandletContext | EAutomationTestFlags::ProductFilter)

bool FSentinelCombatTest::RunTest(const FString& Parameters)
{
    FSentinelCombat Combat;
    const FVector Ahead = FVector::ForwardVector;
    const FVector Edge = Ahead * 31000.0;
    Combat.bSelected = true;
    TestFalse(TEXT("Selection alone cannot fire"), Combat.Step(0.f, Edge, Ahead, true));
    Combat.bAuto = true;
    TestFalse(TEXT("One cm beyond range"), Combat.Step(0.f, Edge + Ahead, Ahead, true));
    TestFalse(TEXT("Outside forward arc"), Combat.Step(0.f, Edge, FVector::RightVector, true));
    TestFalse(TEXT("Occluded"), Combat.Step(0.f, Edge, Ahead, false));
    TestFalse(TEXT("Do not fire inside the shield"), Combat.Step(0.f, Ahead * 500., Ahead, true));
    TestEqual(TEXT("Blocked shots deal no damage"), Combat.Shield, Combat.MaxShield);
    TestTrue(TEXT("Exactly 310 metres is in range"), Combat.Step(0.f, Edge, Ahead, true));
    TestFalse(TEXT("Wait for reload"), Combat.Step(0.40f, Edge, Ahead, true));
    TestEqual(TEXT("Shield takes first hit"), Combat.Shield, 1480.f);
    TestTrue(TEXT("Normal shield contact"), Combat.Impact() == EFlightImpact::Shield);
    TestEqual(TEXT("Shield protects hull"), Combat.Hull, Combat.MaxHull);
    for (int32 Frame = 0; Frame < 100; ++Frame) Combat.Step(0.01f, Edge, Ahead, true);
    TestEqual(TEXT("Fourth shot depletes shield"), Combat.Shield, 0.f);
    TestTrue(TEXT("One shield break"), Combat.Impact() == EFlightImpact::ShieldBreak);
    TestEqual(TEXT("Excess damage reaches hull"), Combat.Hull, 3920.f);
    for (int32 Frame = 0; Frame < 350; ++Frame)
    {
        if (Combat.Step(0.01f, Edge, Ahead, true))
            TestTrue(TEXT("Hull hits until the killing volley"),
                Combat.Impact() == (Combat.Kills ? EFlightImpact::Destruction : EFlightImpact::Hull));
    }
    TestEqual(TEXT("One kill after twelve volleys"), Combat.Kills, 1);
    TestFalse(TEXT("Death clears lock and fire"), Combat.bAuto || Combat.bSelected);
    TestTrue(TEXT("Target remains hidden before respawn"), Combat.Respawn > 11.f);
    Combat.Step(12.f, Edge, Ahead, true);
    TestEqual(TEXT("Restored hull"), Combat.Hull, Combat.MaxHull);
    TestEqual(TEXT("Restored shield"), Combat.Shield, Combat.MaxShield);
    TestFalse(TEXT("No automatic retarget"), Combat.Step(1.f, Edge, Ahead, true));
    return true;
}
#endif
