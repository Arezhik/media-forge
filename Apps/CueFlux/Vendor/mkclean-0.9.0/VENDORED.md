# Vendored mkclean 0.9.0

Upstream archive: https://sourceforge.net/projects/matroska/files/mkclean/mkclean-0.9.0.tar.bz2/download

sha256: 2f5cdcab0e09b65f9fef8949a55ef00ee3dd700e4b4050e245d442347d7cc3db

minilzo, tremor, and the regression tests are removed. LZO is off (`CONFIG_LZO1X` is undefined).

The Xcode `mkclean` target defines `NDEBUG` (release-style build) so `corec/portab.h` does not include `/usr/include/assert.h`.

Generated headers come from cmake with `-DCONFIG_LZO1X=OFF`:

- `corec/corec/corec_config.h`
- `libebml2/ebml2/ebml_config.h`
- `libmatroska2/matroska2/matroska_config.h`
- `mkclean/mkclean_project.h`
