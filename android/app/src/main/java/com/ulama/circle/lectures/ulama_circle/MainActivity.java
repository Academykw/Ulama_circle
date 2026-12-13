package com.ulama.circle.lectures.ulama_circle;

import android.os.Handler;
import android.os.Looper;
import android.os.Build;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import androidx.core.content.ContextCompat;

import androidx.annotation.NonNull;

import com.ryanheise.audioservice.AudioServiceActivity;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

// Extends AudioServiceActivity (required by audio_service for background audio)
// and lets Flutter finish the Android task after a confirmed exit.
public class MainActivity extends AudioServiceActivity {
    private static final String CHANNEL = "ulama/app";

    /// Time for finishAndRemoveTask()'s own teardown/animation to run before we
    /// take the process down. Long enough to look like a normal close, short
    /// enough that the user never sees the window that is being torn down.
    private static final long EXIT_GRACE_MS = 250L;

    // Decode the launcher bitmap and dispatch notification IPC off the Android
    // main thread so foreground messages never stall UI rendering.
    private static final ExecutorService NOTIFICATION_EXECUTOR =
        Executors.newSingleThreadExecutor();
    private static volatile Bitmap cachedLargeIcon;

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel updates = new NotificationChannel(
                "ulama_updates", "Ulama Circle updates", NotificationManager.IMPORTANCE_HIGH);
            getSystemService(NotificationManager.class).createNotificationChannel(updates);
        }
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
            .setMethodCallHandler((call, result) -> {
                if ("finishAndRemoveTask".equals(call.method)) {
                    result.success(null);
                    exitApp();
                } else if ("showNotification".equals(call.method)) {
                    if (Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(
                            this, "android.permission.POST_NOTIFICATIONS") == PackageManager.PERMISSION_GRANTED) {
                        final Context appContext = getApplicationContext();
                        final String id = call.argument("id");
                        final String title = call.argument("title");
                        final String body = call.argument("body");
                        final int notificationId = id == null ? 1 : id.hashCode();
                        NOTIFICATION_EXECUTOR.execute(() -> {
                            final Bitmap largeIcon = getOrDecodeLargeIcon(appContext);
                            Intent intent = new Intent(appContext, MainActivity.class)
                                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
                            PendingIntent tap = PendingIntent.getActivity(appContext, notificationId, intent,
                                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                            NotificationCompat.Builder builder = new NotificationCompat.Builder(appContext, "ulama_updates")
                                .setSmallIcon(R.drawable.ic_stat_ulama)
                                .setLargeIcon(largeIcon)
                                .setContentTitle(title).setContentText(body)
                                .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
                                .setPriority(NotificationCompat.PRIORITY_HIGH)
                                .setColor(0xFFC9A24C).setAutoCancel(true).setContentIntent(tap);
                            NotificationManagerCompat.from(appContext).notify(notificationId, builder.build());
                        });
                    }
                    result.success(null);
                } else {
                    result.notImplemented();
                }
            });
    }

    private static Bitmap getOrDecodeLargeIcon(@NonNull Context appContext) {
        if (cachedLargeIcon == null) {
            cachedLargeIcon = BitmapFactory.decodeResource(
                appContext.getResources(), R.mipmap.ic_launcher);
        }
        return cachedLargeIcon;
    }

    /**
     * Closes the app for real on a confirmed double-back.
     *
     * finishAndRemoveTask() alone was not enough. AudioServiceActivity keeps a
     * CACHED FlutterEngine alive so the media service can outlive the UI, and
     * audio_service's foreground service holds the process up as well. The task
     * disappeared from Recents, but the process (and its detached engine) stayed
     * resident, so Android could bring the activity back as an empty window —
     * the blank screen users saw instead of the app closing.
     *
     * Dart has already stopped playback and saved the listening position before
     * calling this (see MainShell._exitApp), so there is no state left to lose:
     * once the task is gone we end the process so nothing can be restored into
     * a half-torn-down state.
     */
    private void exitApp() {
        finishAndRemoveTask();
        new Handler(Looper.getMainLooper()).postDelayed(() -> {
            // finishAffinity() first so any other activity in the task goes too;
            // killing our own pid then releases the cached engine and the media
            // foreground service with it.
            finishAffinity();
            android.os.Process.killProcess(android.os.Process.myPid());
        }, EXIT_GRACE_MS);
    }
}
