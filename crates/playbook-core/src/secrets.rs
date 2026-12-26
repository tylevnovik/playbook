//! Bind saved credentials to the current Windows user. Exported JSON never
//! contains either the cleartext secret or its platform-specific cipher.
use anyhow::Result;

#[cfg(windows)]
pub(crate) fn convert(bytes: &[u8], protect: bool) -> Result<Vec<u8>> {
    use windows::Win32::{
        Foundation::{HLOCAL, LocalFree},
        Security::Cryptography::{
            CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData, CryptUnprotectData,
        },
    };
    use windows::core::PCWSTR;
    let input = CRYPT_INTEGER_BLOB {
        cbData: bytes.len().try_into()?,
        pbData: bytes.as_ptr().cast_mut(),
    };
    let mut output = CRYPT_INTEGER_BLOB::default();
    // SAFETY: DPAPI reads exactly cbData bytes for the duration of the call.
    // On success it returns a LocalAlloc buffer owned by us until LocalFree.
    unsafe {
        if protect {
            CryptProtectData(
                &input,
                PCWSTR::null(),
                None,
                None,
                None,
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut output,
            )?
        } else {
            CryptUnprotectData(
                &input,
                None,
                None,
                None,
                None,
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut output,
            )?
        }
        if output.pbData.is_null() {
            anyhow::bail!("密钥存储返回空数据")
        }
        let bytes = std::slice::from_raw_parts_mut(output.pbData, output.cbData as usize);
        let copy = bytes.to_vec();
        if !protect {
            for byte in bytes {
                std::ptr::write_volatile(byte, 0)
            }
        }
        let _ = LocalFree(Some(HLOCAL(output.pbData.cast())));
        Ok(copy)
    }
}
#[cfg(not(windows))]
pub(crate) fn convert(_bytes: &[u8], _protect: bool) -> Result<Vec<u8>> {
    anyhow::bail!("Storing API keys requires Windows DPAPI")
}
