#include "cuvc.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdlib.h>
#include <string.h>

struct cuvc_handle {
    IOUSBDeviceInterface **dev;
};

static int prop_int(io_service_t s, CFStringRef key) {
    int v = 0;
    CFTypeRef r = IORegistryEntryCreateCFProperty(s, key, kCFAllocatorDefault, 0);
    if (r) {
        if (CFGetTypeID(r) == CFNumberGetTypeID()) CFNumberGetValue((CFNumberRef)r, kCFNumberIntType, &v);
        CFRelease(r);
    }
    return v;
}

static void prop_str(io_service_t s, CFStringRef key, char *out, size_t n) {
    out[0] = 0;
    CFTypeRef r = IORegistryEntryCreateCFProperty(s, key, kCFAllocatorDefault, 0);
    if (r) {
        if (CFGetTypeID(r) == CFStringGetTypeID()) CFStringGetCString((CFStringRef)r, out, (CFIndex)n, kCFStringEncodingUTF8);
        CFRelease(r);
    }
}

int cuvc_list(uint16_t vendor_id, cuvc_device_info *out, int max) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) != KERN_SUCCESS)
        return 0;
    int count = 0;
    io_service_t s;
    while ((s = IOIteratorNext(it)) && count < max) {
        int vid = prop_int(s, CFSTR("idVendor"));
        if (vendor_id == 0 || vid == vendor_id) {
            cuvc_device_info *d = &out[count++];
            d->vendor_id = (uint16_t)vid;
            d->product_id = (uint16_t)prop_int(s, CFSTR("idProduct"));
            d->location_id = (uint32_t)prop_int(s, CFSTR("locationID"));
            prop_str(s, CFSTR("USB Product Name"), d->product, sizeof d->product);
            prop_str(s, CFSTR("USB Serial Number"), d->serial, sizeof d->serial);
        }
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    return count;
}

cuvc_handle *cuvc_open(uint32_t location_id) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) != KERN_SUCCESS)
        return NULL;
    cuvc_handle *h = NULL;
    io_service_t s;
    while ((s = IOIteratorNext(it))) {
        if ((uint32_t)prop_int(s, CFSTR("locationID")) == location_id && !h) {
            IOCFPlugInInterface **plugin = NULL;
            SInt32 score;
            if (IOCreatePlugInInterfaceForService(s, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID,
                                                  &plugin, &score) == KERN_SUCCESS && plugin) {
                IOUSBDeviceInterface **dev = NULL;
                (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&dev);
                IODestroyPlugInInterface(plugin);
                if (dev) {
                    h = calloc(1, sizeof *h);
                    h->dev = dev;
                }
            }
        }
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    return h;
}

void cuvc_close(cuvc_handle *h) {
    if (!h) return;
    if (h->dev) (*h->dev)->Release(h->dev);
    free(h);
}

int cuvc_config_descriptor(cuvc_handle *h, uint8_t *buf, int max) {
    IOUSBConfigurationDescriptorPtr c;
    IOReturn kr = (*h->dev)->GetConfigurationDescriptorPtr(h->dev, 0, &c);
    if (kr != kIOReturnSuccess) return -(int)(kr & 0xffff);
    int len = USBToHostWord(c->wTotalLength);
    if (len > max) len = max;
    memcpy(buf, c, (size_t)len);
    return len;
}

int cuvc_control(cuvc_handle *h, uint8_t bm_request_type, uint8_t b_request,
                 uint16_t w_value, uint16_t w_index, uint8_t *data, uint16_t length) {
    IOUSBDevRequestTO r = {0};
    r.bmRequestType = bm_request_type;
    r.bRequest = b_request;
    r.wValue = w_value;
    r.wIndex = w_index;
    r.wLength = length;
    r.pData = data;
    r.noDataTimeout = 1000;
    r.completionTimeout = 2000;
    IOReturn kr = (*h->dev)->DeviceRequestTO(h->dev, &r);
    if (kr != kIOReturnSuccess) return -(int)(kr & 0xffff);
    return (int)r.wLenDone;
}
