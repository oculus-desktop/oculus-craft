//! A rendered raster handed to the UI: premultiplied RGBA8, row-major, `width * 4` bytes per row, plus the
//! document revision it shows. Plain data, so it may be read from any thread.
//!
//! Each bridge makes it a C type under its own prefix with [`image_exports!`]:
//!
//! ```ignore
//! pub type QeImage = oculus_craft_ffi::image::Image;
//! oculus_craft_ffi::image_exports!(QeImage, width: qe_image_width, height: qe_image_height, stride: qe_image_stride,
//!     pixels: qe_image_pixels, len: qe_image_len, revision: qe_image_revision, free: qe_image_free);
//! ```

/// A rendered raster.
pub struct Image {
    pub width: u32,
    pub height: u32,
    /// Premultiplied RGBA8, `width * height * 4` bytes.
    pub pixels: Vec<u8>,
    /// The document revision that was drawn, so the UI can tell a stale picture from a current one.
    pub revision: u64,
}

impl Image {
    /// An image from straight (non-premultiplied) RGBA8 pixels, premultiplying them in place.
    pub fn from_straight(width: u32, height: u32, mut pixels: Vec<u8>, revision: u64) -> Self {
        for px in pixels.chunks_exact_mut(4) {
            let a = u32::from(px[3]);
            if a != 255 {
                for c in &mut px[..3] {
                    *c = ((u32::from(*c) * a + 127) / 255) as u8;
                }
            }
        }
        Self { width, height, pixels, revision }
    }

    /// Bytes per row.
    pub fn stride(&self) -> usize {
        self.width as usize * 4
    }

    /// True when the buffer is exactly `width * height * 4` bytes (the invariant the UI relies on).
    pub fn is_consistent(&self) -> bool {
        self.pixels.len() == self.stride() * self.height as usize
    }
}

/// Exports the read accessors and the destructor of an [`Image`] under a bridge's own symbol names.
#[macro_export]
macro_rules! image_exports {
    ($ty:ty, width: $width:ident, height: $height:ident, stride: $stride:ident, pixels: $pixels:ident,
     len: $len:ident, revision: $revision:ident, free: $free:ident) => {
        /// # Safety
        /// `image` must be valid or NULL.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $width(image: *const $ty) -> u32 {
            // SAFETY: valid or null per the contract.
            unsafe { image.as_ref() }.map_or(0, |i| i.width)
        }

        /// # Safety
        /// `image` must be valid or NULL.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $height(image: *const $ty) -> u32 {
            // SAFETY: valid or null per the contract.
            unsafe { image.as_ref() }.map_or(0, |i| i.height)
        }

        /// Bytes per row.
        ///
        /// # Safety
        /// `image` must be valid or NULL.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $stride(image: *const $ty) -> usize {
            // SAFETY: valid or null per the contract.
            unsafe { image.as_ref() }.map_or(0, |i| i.stride())
        }

        /// Premultiplied RGBA8 pixels, `stride * height` bytes, valid until the image is freed.
        ///
        /// # Safety
        /// `image` must be valid or NULL.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $pixels(image: *const $ty) -> *const u8 {
            // SAFETY: valid or null per the contract.
            unsafe { image.as_ref() }.map_or(::std::ptr::null(), |i| i.pixels.as_ptr())
        }

        /// Total byte length of the pixels.
        ///
        /// # Safety
        /// `image` must be valid or NULL.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $len(image: *const $ty) -> usize {
            // SAFETY: valid or null per the contract.
            unsafe { image.as_ref() }.map_or(0, |i| i.pixels.len())
        }

        /// The document revision the image shows.
        ///
        /// # Safety
        /// `image` must be valid or NULL.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $revision(image: *const $ty) -> u64 {
            // SAFETY: valid or null per the contract.
            unsafe { image.as_ref() }.map_or(0, |i| i.revision)
        }

        /// # Safety
        /// `image` must come from the bridge and not be used afterwards.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $free(image: *mut $ty) {
            if !image.is_null() {
                // SAFETY: from Box::into_raw, freed once.
                drop(unsafe { Box::from_raw(image) });
            }
        }
    };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn premultiplies_straight_pixels() {
        let img = Image::from_straight(2, 1, vec![200, 100, 50, 128, 10, 20, 30, 255], 7);
        assert_eq!(&img.pixels[..4], &[100, 50, 25, 128]);
        assert_eq!(&img.pixels[4..], &[10, 20, 30, 255]);
        assert_eq!((img.stride(), img.revision), (8, 7));
        assert!(img.is_consistent());
    }

    #[test]
    fn detects_a_short_buffer() {
        let img = Image { width: 2, height: 2, pixels: vec![0; 8], revision: 0 };
        assert!(!img.is_consistent());
    }
}
