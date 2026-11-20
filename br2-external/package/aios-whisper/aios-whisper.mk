################################################################################
#
# aios-whisper
#
# CPU-only whisper.cpp (v1.9.5): whisper-cli for on-device speech to text.
# MIT license. The ggml weights are not part of this package.
#
################################################################################

AIOS_WHISPER_VERSION = 1.9.5
AIOS_WHISPER_SITE = https://github.com/ggml-org/whisper.cpp/archive/refs/tags
AIOS_WHISPER_SOURCE = v1.9.5.tar.gz
AIOS_WHISPER_LICENSE = MIT
AIOS_WHISPER_LICENSE_FILES = LICENSE

# armv8-a matches QEMU's cortex-a53. Native detection would probe the build
# machine and can emit instructions the guest cannot run.
AIOS_WHISPER_CONF_OPTS = \
	-DGGML_NATIVE=OFF \
	-DGGML_CPU_ARM_ARCH=armv8-a \
	-DGGML_OPENMP=OFF \
	-DGGML_BLAS=OFF \
	-DGGML_CUDA=OFF \
	-DGGML_METAL=OFF \
	-DGGML_VULKAN=OFF \
	-DGGML_RPC=OFF \
	-DGGML_CCACHE=OFF \
	-DWHISPER_BUILD_TESTS=OFF \
	-DWHISPER_BUILD_EXAMPLES=ON \
	-DWHISPER_BUILD_SERVER=OFF \
	-DWHISPER_SDL2=OFF \
	-DWHISPER_CURL=OFF \
	-DWHISPER_BUILD_IS_DEV=OFF \
	-DBUILD_SHARED_LIBS=OFF

$(eval $(cmake-package))
