#ifndef ECHO_MPV_C_ABI_H
#define ECHO_MPV_C_ABI_H

#include <stdint.h>

typedef struct echo_mpv_handle echo_mpv_handle;

typedef enum echo_mpv_format {
  ECHO_MPV_FORMAT_NONE = 0,
  ECHO_MPV_FORMAT_STRING = 1,
  ECHO_MPV_FORMAT_OSD_STRING = 2,
  ECHO_MPV_FORMAT_FLAG = 3,
  ECHO_MPV_FORMAT_INT64 = 4,
  ECHO_MPV_FORMAT_DOUBLE = 5,
  ECHO_MPV_FORMAT_NODE = 6,
  ECHO_MPV_FORMAT_NODE_ARRAY = 7,
  ECHO_MPV_FORMAT_NODE_MAP = 8,
  ECHO_MPV_FORMAT_BYTE_ARRAY = 9
} echo_mpv_format;

typedef enum echo_mpv_event_id {
  ECHO_MPV_EVENT_NONE = 0,
  ECHO_MPV_EVENT_SHUTDOWN = 1,
  ECHO_MPV_EVENT_START_FILE = 6,
  ECHO_MPV_EVENT_END_FILE = 7,
  ECHO_MPV_EVENT_FILE_LOADED = 8,
  ECHO_MPV_EVENT_PLAYBACK_RESTART = 21,
  ECHO_MPV_EVENT_PROPERTY_CHANGE = 22
} echo_mpv_event_id;

typedef enum echo_mpv_end_file_reason {
  ECHO_MPV_END_FILE_REASON_EOF = 0,
  ECHO_MPV_END_FILE_REASON_STOP = 2,
  ECHO_MPV_END_FILE_REASON_QUIT = 3,
  ECHO_MPV_END_FILE_REASON_ERROR = 4,
  ECHO_MPV_END_FILE_REASON_REDIRECT = 5
} echo_mpv_end_file_reason;

enum {
  ECHO_MPV_ERROR_LOADING_FAILED = -13,
  ECHO_MPV_ERROR_AO_INIT_FAILED = -14,
  ECHO_MPV_ERROR_NOTHING_TO_PLAY = -16
};

typedef struct echo_mpv_event {
  int event_id;
  int error;
  uint64_t reply_userdata;
  void *data;
} echo_mpv_event;

typedef struct echo_mpv_event_end_file {
  int reason;
  int error;
} echo_mpv_event_end_file;

typedef struct echo_mpv_event_property {
  const char *name;
  echo_mpv_format format;
  void *data;
} echo_mpv_event_property;

struct echo_mpv_node_list;

typedef struct echo_mpv_node {
  union {
    char *string;
    int flag;
    int64_t int64;
    double double_;
    struct echo_mpv_node_list *list;
    void *ba;
  } u;
  echo_mpv_format format;
} echo_mpv_node;

typedef struct echo_mpv_node_list {
  int num;
  echo_mpv_node *values;
  char **keys;
} echo_mpv_node_list;

#endif  // ECHO_MPV_C_ABI_H
