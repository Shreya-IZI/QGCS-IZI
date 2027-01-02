#pragma once

#include <QtGui/QImage>
#include <QtMultimedia/QVideoFrame>

#if defined(QGC_HAS_ANY_GPU_PATH)
#include <QtMultimedia/private/qvideoframe_p.h>

#include "GstHwVideoBuffer.h"
#endif

/// The picture of a video frame that is also being shown. Reading a frame held in GPU memory with
/// QVideoFrame::toImage() alone uses it up, and the video on screen turns black for that frame.
[[nodiscard]] inline QImage imageOfLiveFrame(const QVideoFrame& frame)
{
#if defined(QGC_HAS_ANY_GPU_PATH)
    if (auto* const buffer = dynamic_cast<GstHwVideoBuffer*>(QVideoFramePrivate::hwBuffer(frame))) {
        buffer->setKeepSample(true);
        const QImage image = frame.toImage();
        buffer->setKeepSample(false);
        return image;
    }
#endif
    return frame.toImage();
}
