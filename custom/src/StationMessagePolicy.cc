#include "StationMessagePolicy.h"

namespace {
using StationMessagePolicy::Kind;

Kind classifyCommand(uint16_t command)
{
    switch (command) {
    case MAV_CMD_REQUEST_MESSAGE:
    case MAV_CMD_SET_MESSAGE_INTERVAL:
    case MAV_CMD_GET_MESSAGE_INTERVAL:
    case MAV_CMD_REQUEST_PROTOCOL_VERSION:
    case MAV_CMD_REQUEST_AUTOPILOT_CAPABILITIES:
    case MAV_CMD_REQUEST_CAMERA_INFORMATION:
    case MAV_CMD_REQUEST_CAMERA_SETTINGS:
    case MAV_CMD_REQUEST_CAMERA_CAPTURE_STATUS:
    case MAV_CMD_REQUEST_CAMERA_IMAGE_CAPTURE:
    case MAV_CMD_REQUEST_STORAGE_INFORMATION:
    case MAV_CMD_REQUEST_FLIGHT_INFORMATION:
    case MAV_CMD_REQUEST_VIDEO_STREAM_INFORMATION:
    case MAV_CMD_REQUEST_VIDEO_STREAM_STATUS:
    case MAV_CMD_GET_HOME_POSITION:
        return Kind::Harmless;

    case MAV_CMD_DO_GIMBAL_MANAGER_PITCHYAW:
    case MAV_CMD_DO_GIMBAL_MANAGER_CONFIGURE:
    case MAV_CMD_DO_MOUNT_CONFIGURE:
    case MAV_CMD_DO_MOUNT_CONTROL:
    case MAV_CMD_DO_DIGICAM_CONFIGURE:
    case MAV_CMD_DO_DIGICAM_CONTROL:
    case MAV_CMD_DO_CONTROL_VIDEO:
    case MAV_CMD_DO_SET_CAM_TRIGG_DIST:
    case MAV_CMD_DO_SET_CAM_TRIGG_INTERVAL:
    case MAV_CMD_DO_TRIGGER_CONTROL:
    case MAV_CMD_SET_CAMERA_MODE:
    case MAV_CMD_SET_CAMERA_ZOOM:
    case MAV_CMD_SET_CAMERA_FOCUS:
    case MAV_CMD_SET_CAMERA_SOURCE:
    case MAV_CMD_RESET_CAMERA_SETTINGS:
    case MAV_CMD_STORAGE_FORMAT:
    case MAV_CMD_IMAGE_START_CAPTURE:
    case MAV_CMD_IMAGE_STOP_CAPTURE:
    case MAV_CMD_VIDEO_START_CAPTURE:
    case MAV_CMD_VIDEO_STOP_CAPTURE:
    case MAV_CMD_VIDEO_START_STREAMING:
    case MAV_CMD_VIDEO_STOP_STREAMING:
    case MAV_CMD_CAMERA_TRACK_POINT:
    case MAV_CMD_CAMERA_TRACK_RECTANGLE:
    case MAV_CMD_CAMERA_STOP_TRACKING:
        return Kind::Camera;

    case MAV_CMD_DO_SET_ROI:
    case MAV_CMD_DO_SET_ROI_LOCATION:
    case MAV_CMD_DO_SET_ROI_WPNEXT_OFFSET:
    case MAV_CMD_DO_SET_ROI_SYSID:
    case MAV_CMD_DO_SET_ROI_NONE:
        return Kind::CameraAndFlight;

    default:
        return Kind::Flight;
    }
}

// The opcodes of the MAVLink file transfer protocol that only read
Kind classifyFileTransfer(const mavlink_message_t& message)
{
    constexpr int kOpcodeOffset = 3;
    mavlink_file_transfer_protocol_t transfer{};
    mavlink_msg_file_transfer_protocol_decode(&message, &transfer);
    switch (transfer.payload[kOpcodeOffset]) {
    case MAV_FTP_OPCODE_NONE:
    case MAV_FTP_OPCODE_TERMINATESESSION:
    case MAV_FTP_OPCODE_RESETSESSION:
    case MAV_FTP_OPCODE_LISTDIRECTORY:
    case MAV_FTP_OPCODE_OPENFILERO:
    case MAV_FTP_OPCODE_READFILE:
    case MAV_FTP_OPCODE_CALCFILECRC:
    case MAV_FTP_OPCODE_BURSTREADFILE:
        return Kind::Harmless;
    default:
        return Kind::Flight;
    }
}
}  // namespace

StationMessagePolicy::Kind StationMessagePolicy::classify(const mavlink_message_t& message)
{
    switch (message.msgid) {
    // Decoded as a whole: trailing zeros are cut off a packed message, so reading a single field can return its checksum
    case MAVLINK_MSG_ID_COMMAND_LONG: {
        mavlink_command_long_t command{};
        mavlink_msg_command_long_decode(&message, &command);
        return classifyCommand(command.command);
    }
    case MAVLINK_MSG_ID_COMMAND_INT: {
        mavlink_command_int_t command{};
        mavlink_msg_command_int_decode(&message, &command);
        return classifyCommand(command.command);
    }
    case MAVLINK_MSG_ID_FILE_TRANSFER_PROTOCOL:
        return classifyFileTransfer(message);

    case MAVLINK_MSG_ID_HEARTBEAT:
    case MAVLINK_MSG_ID_PING:
    case MAVLINK_MSG_ID_TIMESYNC:
    case MAVLINK_MSG_ID_COMMAND_ACK:
    case MAVLINK_MSG_ID_REQUEST_DATA_STREAM:
    case MAVLINK_MSG_ID_REQUEST_EVENT:
    case MAVLINK_MSG_ID_PARAM_REQUEST_READ:
    case MAVLINK_MSG_ID_PARAM_REQUEST_LIST:
    case MAVLINK_MSG_ID_PARAM_EXT_REQUEST_READ:
    case MAVLINK_MSG_ID_PARAM_EXT_REQUEST_LIST:
    case MAVLINK_MSG_ID_MISSION_REQUEST:
    case MAVLINK_MSG_ID_MISSION_REQUEST_INT:
    case MAVLINK_MSG_ID_MISSION_REQUEST_LIST:
    case MAVLINK_MSG_ID_MISSION_ACK:
    case MAVLINK_MSG_ID_LOG_REQUEST_LIST:
    case MAVLINK_MSG_ID_LOG_REQUEST_DATA:
    case MAVLINK_MSG_ID_LOG_REQUEST_END:
        return Kind::Harmless;

    case MAVLINK_MSG_ID_PARAM_EXT_SET:
    case MAVLINK_MSG_ID_GIMBAL_MANAGER_SET_ATTITUDE:
    case MAVLINK_MSG_ID_GIMBAL_MANAGER_SET_PITCHYAW:
    case MAVLINK_MSG_ID_GIMBAL_MANAGER_SET_MANUAL_CONTROL:
    case MAVLINK_MSG_ID_GIMBAL_DEVICE_SET_ATTITUDE:
        return Kind::Camera;

    case MAVLINK_MSG_ID_SET_MODE:
    case MAVLINK_MSG_ID_PARAM_SET:
    case MAVLINK_MSG_ID_MISSION_COUNT:
    case MAVLINK_MSG_ID_MISSION_ITEM:
    case MAVLINK_MSG_ID_MISSION_ITEM_INT:
    case MAVLINK_MSG_ID_MISSION_CLEAR_ALL:
    case MAVLINK_MSG_ID_MISSION_SET_CURRENT:
    case MAVLINK_MSG_ID_MISSION_WRITE_PARTIAL_LIST:
    case MAVLINK_MSG_ID_SET_POSITION_TARGET_GLOBAL_INT:
    case MAVLINK_MSG_ID_SET_POSITION_TARGET_LOCAL_NED:
    case MAVLINK_MSG_ID_SET_ATTITUDE_TARGET:
    case MAVLINK_MSG_ID_SERIAL_CONTROL:
    case MAVLINK_MSG_ID_LOG_ERASE:
    case MAVLINK_MSG_ID_SETUP_SIGNING:
        return Kind::Flight;

    default:
        return Kind::Background;
    }
}
