# ============================================================================
# Camera Unit Tests
# Tests for camera management and control
# ============================================================================

target_sources(${CMAKE_PROJECT_NAME}
    PRIVATE
        ChangeDetectorTest.cc
        ChangeDetectorTest.h
        ChangeFinderTest.cc
        ChangeFinderTest.h
        CoordinateDisplayTest.cc
        CoordinateDisplayTest.h
        GremsyVioPayloadAdapterTest.cc
        GremsyVioPayloadAdapterTest.h
        ImageAcquisitionManagerTest.cc
        ImageAcquisitionManagerTest.h
        LensCalibrationTest.cc
        LensCalibrationTest.h
        MappingControllerTest.cc
        MappingControllerTest.h
        MeasureOverlayTest.cc
        MeasureOverlayTest.h
        ReadingsLayoutTest.cc
        ReadingsLayoutTest.h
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

add_qgc_test(ChangeDetectorTest LABELS Unit)
add_qgc_test(ChangeFinderTest LABELS Unit)
add_qgc_test(CoordinateDisplayTest LABELS Unit)
add_qgc_test(GremsyVioPayloadAdapterTest LABELS Unit)
add_qgc_test(ImageAcquisitionManagerTest LABELS Integration Vehicle)
add_qgc_test(LensCalibrationTest LABELS Unit)
add_qgc_test(MappingControllerTest LABELS Unit)
add_qgc_test(MeasureOverlayTest LABELS Unit)
add_qgc_test(ReadingsLayoutTest LABELS Unit)
add_qgc_test(QGCCameraManagerTest LABELS Integration Vehicle)
add_qgc_test(SeaSplashDetectorTest LABELS Integration Vehicle)
add_qgc_test(SmallSplashFinderTest LABELS Unit)
add_qgc_test(VehicleCameraControlTest LABELS Integration Vehicle)
add_qgc_test(QGCVideoStreamInfoTest LABELS Unit Camera)
add_qgc_test(VideoManagerTest LABELS Unit)
