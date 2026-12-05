#ifndef CUVC_H
#define CUVC_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint32_t location_id;
    uint16_t vendor_id;
    uint16_t product_id;
    char product[128];
    char serial[64];
} cuvc_device_info;

typedef struct cuvc_handle cuvc_handle;

/// Enumerate USB devices. vendor_id 0 = any. Returns count written (<= max).
int cuvc_list(uint16_t vendor_id, cuvc_device_info *out, int max);

/// Open by IORegistry location ID. Does NOT claim the device: the system UVC
/// driver keeps streaming video; we only issue control requests on endpoint 0.
cuvc_handle *cuvc_open(uint32_t location_id);
void cuvc_close(cuvc_handle *h);

/// Copy the active configuration descriptor. Returns total length, or negative on error.
int cuvc_config_descriptor(cuvc_handle *h, uint8_t *buf, int max);

/// Raw control transfer on endpoint 0. Returns bytes transferred, or a negative
/// IOReturn low word on error.
int cuvc_control(cuvc_handle *h, uint8_t bm_request_type, uint8_t b_request,
                 uint16_t w_value, uint16_t w_index, uint8_t *data, uint16_t length);

#ifdef __cplusplus
}
#endif
#endif
