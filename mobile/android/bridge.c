#include <jni.h>
#include <stdlib.h>
#include "chotu.h"

typedef struct {
    JNIEnv *env;
    jobject sink;
    jmethodID method;
} Callback;

static bool send_pcm(void *context, const float *samples, size_t count) {
    Callback *cb = context;
    JNIEnv *env = cb->env;
    jfloatArray data = (*env)->NewFloatArray(env, (jsize)count);
    if (!data) return false;
    (*env)->SetFloatArrayRegion(env, data, 0, (jsize)count, samples);
    jboolean keep = JNI_FALSE;
    if (!(*env)->ExceptionCheck(env)) {
        keep = (*env)->CallBooleanMethod(env, cb->sink, cb->method, data);
    }
    (*env)->DeleteLocalRef(env, data);
    return !(*env)->ExceptionCheck(env) && keep;
}

JNIEXPORT jlong JNICALL Java_com_chotu_tts_ChotuTts_nativeCreate(JNIEnv *env, jclass cls) {
    return (jlong)chotu_create();
}

JNIEXPORT jlong JNICALL Java_com_chotu_tts_ChotuTts_nativeCancel(JNIEnv *env, jclass cls, jlong id) {
    return (jlong)chotu_cancel(id);
}

JNIEXPORT void JNICALL Java_com_chotu_tts_ChotuTts_nativeDestroy(JNIEnv *env, jclass cls, jlong id) {
    chotu_destroy(id);
}

JNIEXPORT jint JNICALL Java_com_chotu_tts_ChotuTts_nativeRun(
    JNIEnv *env, jclass cls, jlong id, jlong epoch, jbyteArray text, jint voice,
    jbyteArray path, jobject sink) {
    if (!text) return 3;
    Callback cb = {env, sink, NULL};
    if (sink) {
        jclass type = (*env)->GetObjectClass(env, sink);
        if (!type) return 4;
        cb.method = (*env)->GetMethodID(env, type, "onPcm", "([F)Z");
        if (!cb.method) return 4;
    }
    // Use standard UTF-8 and avoid holding JVM arrays across inference or callbacks.
    jsize len = (*env)->GetArrayLength(env, text);
    jsize n = path ? (*env)->GetArrayLength(env, path) : 0;
    uint8_t *buf = malloc((size_t)len + (size_t)n + 1);
    if (!buf) return 4;
    (*env)->GetByteArrayRegion(env, text, 0, len, (jbyte *)buf);
    if (n && !(*env)->ExceptionCheck(env)) {
        (*env)->GetByteArrayRegion(env, path, 0, n, (jbyte *)(buf + len));
    }
    int result = 4;
    if (!(*env)->ExceptionCheck(env)) {
        result = chotu_run(id, epoch, buf, len, voice, buf + len, n, sink ? send_pcm : NULL, &cb);
    }
    free(buf);
    return result;
}
