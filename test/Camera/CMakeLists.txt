# ============================================================================
# Camera Unit Tests
# Tests for camera management and control
# ============================================================================

target_sources(${CMAKE_PROJECT_NAME}
    PRIVATE
        ImageAcquisitionManagerTest.cc
        ImageAcquisitionManagerTest.h
        LensCalibrationTest.cc
        LensCalibrationTest.h
        QGCCameraManagerTest.cc
        QGCCameraManagerTest.h
        VehicleCameraControlTest.cc
        VehicleCameraControlTest.h
        QGCVideoStreamInfoTest.cc
        QGCVideoStreamInfoTest.h
        SeaSplashDetectorTest.cc
        SeaSplashDetectorTest.h
        SmallSplashFinderTest.cc
        SmallSplashFinderTest.h
        VideoManagerTest.cc
        VideoManagerTest.h
)

target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

add_qgc_test(ImageAcquisitionManagerTest LABELS Integration Vehicle)
add_qgc_test(LensCalibrationTest LABELS Unit)
add_qgc_test(QGCCameraManagerTest LABELS Integration Vehicle)
add_qgc_test(SeaSplashDetectorTest LABELS Integration Vehicle)
add_qgc_test(SmallSplashFinderTest LABELS Unit)
add_qgc_test(VehicleCameraControlTest LABELS Integration Vehicle)
add_qgc_test(QGCVideoStreamInfoTest LABELS Unit Camera)
add_qgc_test(VideoManagerTest LABELS Unit)
