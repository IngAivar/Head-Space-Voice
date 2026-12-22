use jni::{
    objects::{JObject, JString},
    sys::jbyteArray,
    JNIEnv,
};
use std::{fs::File, io::BufReader};

fn decode(path: &str, index: i32, detailed: bool) -> Option<Vec<u8>> {
    if path.to_ascii_lowercase().ends_with(".cbr") {
        let mut limits = rar_reader::Limits::default();
        limits.max_memory = 32 << 20;
        limits.max_entry_size = 24 << 20;
        limits.max_total_size = 256 << 20;
        limits.max_entries = 4096;
        let mut rar =
            rar_reader::Archive::with_limits(BufReader::new(File::open(path).ok()?), limits)
                .ok()?;
        let mut result = Vec::new();
        if index < 0 {
            for entry in rar.entries() {
                if entry.is_file() {
                    let name = entry.sanitized_path().ok()?;
                    if name.len() > 1024 || name.contains('\0') {
                        return None;
                    }
                    result.extend_from_slice(name.as_bytes());
                }
                result.push(0);
            }
        } else {
            rar.extract(index as usize, &mut result).ok()?;
        }
        return Some(result);
    }
    use djvu_rs::{
        resource_limits::{ParseOptions, ResourceLimits},
        Document,
    };
    let mut limits = ResourceLimits::default();
    limits.max_file_bytes = Some(96 << 20);
    limits.max_pages = Some(4096);
    limits.max_components = Some(8192);
    limits.max_page_pixels = Some(40000000);
    limits.max_decoded_bytes = Some(192 << 20);
    limits.max_render_pixels = Some(4000000);
    let mut opts = ParseOptions::default();
    opts.limits = Some(limits);
    if std::fs::metadata(path).ok()?.len() > 96 << 20 {
        return None;
    }
    let document = Document::from_bytes_with_options(std::fs::read(path).ok()?, &opts)
        .map_err(|_err| {
            #[cfg(test)]
            eprintln!("Err({_err:?})");
        })
        .ok()?;
    if index < 0 {
        return Some((document.page_count() as i32).to_be_bytes().to_vec());
    }
    let page = document.page(index as usize).ok()?;
    let (w, h) = (page.width(), page.height());
    if w == 0 || h == 0 || w > 16000 || h > 16000 {
        return None;
    }
    let scale = ((if detailed { 4000000.0 } else { 1300000.0 }) / (w as f64 * h as f64))
        .sqrt()
        .min(1.0);
    let (w, h) = ((w as f64 * scale) as u32, (h as f64 * scale) as u32);
    let pix = page.render_to_size(w, h).ok()?;
    let mut out = Vec::with_capacity(pix.data.len() + 8);
    out.extend(w.to_be_bytes());
    out.extend(h.to_be_bytes());
    out.extend(pix.data);
    Some(out)
}

#[no_mangle]
pub extern "system" fn Java_ru_headspace_headspace_1voice_NativePages_decode(
    mut env: JNIEnv,
    _obj: JObject,
    path: JString,
    index: i32,
    detailed: u8,
) -> jbyteArray {
    let Ok(name) = env.get_string(&path) else {
        return std::ptr::null_mut();
    };
    let name: String = name.into();
    std::panic::catch_unwind(|| decode(&name, index, detailed != 0))
        .ok()
        .flatten()
        .and_then(|b| env.byte_array_from_slice(&b).ok())
        .map(|b| b.into_raw())
        .unwrap_or(std::ptr::null_mut())
}
#[cfg(test)]
#[test]
fn djvu_sample() {
    let Ok(path) = std::env::var("HSV_DJVU_SAMPLE") else {
        return;
    };
    let doc = djvu_rs::Document::from_bytes(std::fs::read(&path).unwrap()).unwrap();
    println!("{} pages", doc.page_count());
    assert!(decode(&path, -1, false).is_some());
    assert!(decode(&path, 0, false).is_some());
}
