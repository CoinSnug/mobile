package com.coinsnug.wallet;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.graphics.ImageFormat;
import android.hardware.camera2.*;
import android.media.Image;
import android.media.ImageReader;
import android.os.*;
import android.util.Size;
import java.nio.ByteBuffer;
import java.util.Collections;

// Camera callbacks and method-channel calls are serialized on the activity looper.
final class WalletCamera {
    private final Activity activity;
    private final Handler main = new Handler(Looper.getMainLooper());
    private CameraDevice device;
    private CameraCaptureSession session;
    private ImageReader reader;
    private byte[] latest;
    private int epoch;
    private final java.util.concurrent.ExecutorService worker=java.util.concurrent.Executors.newSingleThreadExecutor();
    void close(){ stop(); worker.shutdownNow(); }

    void poll(io.flutter.plugin.common.MethodChannel.Result reply) {
        if(reader==null){reply.error("closed",null,null);return;}
        byte[] data=frame();
        if(data==null){reply.success(null);return;}
        int run=epoch;
        worker.execute(()-> {
            String value;
            try { value=QrReader.decode(data); }
            catch (RuntimeException e) { value=null; }
            final String code=value;
            main.post(()-> {
                if(epoch!=run) { reply.success(null); return; }
                if(code!=null){ stop(); reply.success(code); }
                else reply.success(data);
            });
        });
    }
    private long last;
    WalletCamera(Activity owner) { activity = owner; }

    void stop() {
        epoch++;
        latest = null;
        if (session != null) try {session.close();} catch(RuntimeException ignored){}
        if (device != null) try {device.close();} catch(RuntimeException ignored){}
        if (reader != null) try {reader.close();} catch(RuntimeException ignored){}
        session = null;
        device = null;
        reader = null;
    }

    byte[] frame() {
        if (reader == null) throw new IllegalStateException();
        byte[] data = latest;
        latest = null;
        return data;
    }

    String start() throws CameraAccessException {
        stop();
        if (Build.VERSION.SDK_INT >= 23 &&
            activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            
            return "permission";
        }
        CameraManager manager = (CameraManager)activity.getSystemService(Activity.CAMERA_SERVICE);
        String selected = null;
        Size size = null;
        int best = Integer.MAX_VALUE;
        for (String id : manager.getCameraIdList()) {
            CameraCharacteristics c = manager.getCameraCharacteristics(id);
            android.hardware.camera2.params.StreamConfigurationMap map =
                c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP);
            if (map == null) continue;
            Size[] sizes = map.getOutputSizes(ImageFormat.YUV_420_888);
            if (sizes == null) continue;
            for (Size s : sizes) {
                int w = s.getWidth(), h = s.getHeight();
                if (w < 320 || h < 240 || w > 1280 || h > 1280 || w*h > 921600) continue;
                int score = Math.abs(800*600-w*h);
                if (!Integer.valueOf(CameraCharacteristics.LENS_FACING_BACK).equals(c.get(CameraCharacteristics.LENS_FACING))) score += 1000000;
                if (score < best) { best = score; selected = id; size = s; }
            }
        }
        if (selected == null) throw new IllegalStateException();
        final int run = epoch;
        CameraCharacteristics c = manager.getCameraCharacteristics(selected);
        final int sensor = c.get(CameraCharacteristics.SENSOR_ORIENTATION)/90;
        final int[] focus = c.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES);
        reader = ImageReader.newInstance(size.getWidth(), size.getHeight(), ImageFormat.YUV_420_888, 3);
        reader.setOnImageAvailableListener(r -> {
            if (epoch != run) return;
            try (Image img = r.acquireLatestImage()) {
                long now = SystemClock.elapsedRealtime();
                if (img == null || now-last < 75) return;
                last = now;
                Image.Plane y = img.getPlanes()[0];
                ByteBuffer b = y.getBuffer();
                int w = img.getWidth(), h = img.getHeight(), start = b.position();
                byte[] data = new byte[5+w*h];
                data[0]=(byte)(w>>8); data[1]=(byte)w;
                data[2]=(byte)(h>>8); data[3]=(byte)h;
                data[4]=(byte)((sensor+4-activity.getWindowManager().getDefaultDisplay().getRotation())%4);
                for (int row=0; row<h; row++) {
                    b.position(start+row*y.getRowStride());
                    b.get(data, 5+row*w, w);
                }
                latest = data;
            } catch (RuntimeException e) { stop(); }
        }, main);
        main.postDelayed(() -> { if (epoch == run) stop(); }, 50000);
        manager.openCamera(selected, new CameraDevice.StateCallback() {
            @Override public void onDisconnected(CameraDevice d) { d.close(); if (epoch==run) stop(); }
            @Override public void onError(CameraDevice d,int code) { onDisconnected(d); }
            @Override public void onOpened(CameraDevice d) {
                if (epoch!=run) { d.close(); return; }
                device=d;
                try {
                    CaptureRequest.Builder request=d.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);
                    request.addTarget(reader.getSurface());
                    if (focus!=null) for (int mode:focus)
                        if (mode==CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                            request.set(CaptureRequest.CONTROL_AF_MODE,mode);
                    d.createCaptureSession(Collections.singletonList(reader.getSurface()),
                        new CameraCaptureSession.StateCallback() {
                            @Override public void onConfigureFailed(CameraCaptureSession s) { s.close(); if (epoch==run) stop(); }
                            @Override public void onConfigured(CameraCaptureSession s) {
                                if (epoch!=run) { s.close(); return; }
                                session=s;
                                try { s.setRepeatingRequest(request.build(),null,main); }
                                catch (Exception e) { stop(); }
                            }
                        },main);
                } catch (Exception e) { stop(); }
            }
        }, main);
        return "ok";
    }
}
