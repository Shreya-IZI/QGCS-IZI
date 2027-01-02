#pragma once

#include "MAVLinkLib.h"

/// Sorts outgoing drone messages by what they do, so a crew station only sends what its role allows.
namespace StationMessagePolicy
{
enum class Kind
{
    Harmless,         ///< Only asks for data, or keeps the connection alive
    Camera,           ///< Moves or operates the camera
    CameraAndFlight,  ///< Aims the camera, but may also turn the drone
    Flight,           ///< Flies or changes the drone, chosen by the operator
    Background,       ///< Anything else, sent by the app on its own. Unknown messages count as this.
};

[[nodiscard]] Kind classify(const mavlink_message_t& message);
}  // namespace StationMessagePolicy
