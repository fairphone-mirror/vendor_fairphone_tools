#!/bin/bash

set -e
set -u

if [ -n "${OTATOOLS_DIR:-}" ]; then
    export PATH="${OTATOOLS_DIR}/bin:${PATH}"
fi

FP_TOOLS_BIN_DIR="$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
readonly FP_TOOLS_BIN_DIR

usage() {
    cat >&2 << EOF
Usage: $0 <DEVICE> <PAYLOAD_BIN> [--source_build_dir SOURCE_BUILD_DIR]

Extract an (incremental) payload.bin from a OTA zip file.

Extract the partition image contents of a payload.bin file. First extract the payload.bin file from
an Android full or incremental OTA zip archive. Then this tool will extract the partition images
that the OTA image would produce on a device it is installed on.

Required parameters:
    DEVICE: Device type of which to process a payload.bin for. Supported devices: FP4.

    PAYLOAD_BIN: payload.bin file extracted from a OTA zip file.

Optional parameters:
    SOURCE_BUILD_DIR: If the payload.bin comes from an incremental (not full) OTA image, then
        specify the location here of the Android build (release) package that contains the Android
        partition images of the source build. The source build is the build the incremental OTA
        would get applied on to update a device to a destination build version. Provide the folder
        containing the actual image files such as super.img etc. The tool here will take care of
        unpacking those images as needed and matching image file names with physical partition
        names.
EOF
}

check_tools() {
    local -ra required_tools=(ota_extractor lpunpack simg2img)

    local -a missing_tools=()
    local tool
    for tool in "${required_tools[@]}"; do
        if ! which "${tool}" &>/dev/null; then
            missing_tools+=("${tool}")
        fi
    done

    if [ "${#missing_tools[@]}" -ne 0 ]; then
        echo >&2 "ERROR: Required tools not found: ${missing_tools[*]}
    Make sure to have them in your path or set OTATOOLS_DIR to an unzip otatools.zip built from an
    Android version not older than the one you intend to process here."
        exit 1
    fi
}

# We don't really have a generic way to map between file names of "radio" partition images and their
# physical partition names. OTA images refer only to the physical partition names, but our release
# packages typically use partition file names as they come out of the build system. Hard code the
# mappings per device here.
RADIO_FILES_FP4=(
    bluetooth BTFM.bin
    devcfg devcfg.mbn
    dsp dspso.bin
    modem NON-HLOS.bin
    xbl xbl.elf
    tz tz.mbn
    hyp hyp.mbn
    keymaster km41.mbn
    storsec storsec.mbn
    abl abl_ecc.elf
    tunning study.tar
    aop aop.mbn
    featenabler featenabler.mbn
    imagefv imagefv.elf
    logfs logfs_ufs_8mb.bin
    multiimgoem multi_image.mbn
    qupfw qupv3fw.elf
    toolsfv tools.fv
    uefisecapp uefi_sec.mbn
    xbl_config xbl_config.elf
    ddr zeros_5sectors.bin
    core_nhlos Core_NON-HLOS.bin
)
RADIO_FILES_FP5=(
    abl abl.elf
    aop aop.mbn
    bluetooth BTFM.bin
    cpucp cpucp.elf
    devcfg devcfg.mbn
    dsp dspso.bin
    featenabler featenabler.mbn
    hyp hypvm.mbn
    imagefv imagefv.elf
    keymaster km41.mbn
    modem NON-HLOS.bin
    multiimgoem multi_image.mbn
    qupfw qupv3fw.elf
    shrm shrm.elf
    studybk study.tar
    tz tz.mbn
    uefisecapp uefi_sec.mbn
    xbl xbl.elf
    xbl_config xbl_config.elf
)

parse_args() {
    SOURCE_BUILD_DIR=
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -s|--source-build-dir)
                SOURCE_BUILD_DIR="$2"; shift 2
                ;;
            -*)
                echo >&2 "ERROR: Unknown option $1"
                usage
                exit 1
                ;;
            *)
                positional_args+=("$1"); shift
            ;;
        esac
    done
    if [ "${#positional_args[@]}" -ne 2 ]; then
        echo >&2 "ERROR: Expected 2 positional parameters but found ${#positional_args[@]}."
        usage
        exit 1
    fi

    declare -rg DEVICE="${positional_args[0]}"
    declare -rg PAYLOAD_BIN="${positional_args[1]}"
    declare -rg SOURCE_BUILD_DIR

    case "${DEVICE}" in
        FP4) RADIO_FILES=("${RADIO_FILES_FP4[@]}") ;;
        FP5) RADIO_FILES=("${RADIO_FILES_FP5[@]}") ;;
        *)
            echo >&2 "ERROR: Unsupported device: ${DEVICE}"
            usage
            exit 1
            ;;
    esac
    declare -rga RADIO_FILES
}

_create_radio_symlinks() {
    while [ $# -ne 0 ]; do
        local part="$1"; local file="$2"; shift 2
        # If ln fails, then either because the link already exists or because we're working with a
        # source package that uses partition names as file names, or because the package is just
        # faulty. Anyway, we'll get a failure later if anything here is incomplete.
        ln -sv "${file}" "${part}.img" || true
    done
}

prepare_source() {
    if [ -z "${SOURCE_BUILD_DIR}" ]; then
        echo >&2 "INFO: No SOURCE_BUILD_DIR specified. payload.bin must be a full OTA."
        return 0
    fi

    pushd "${SOURCE_BUILD_DIR}"

    # OTAs work on logical partitions inside the super.img, not on the physical super partition.
    echo >&2 "INFO: Unpacking super*.img in ${SOURCE_BUILD_DIR} ..."
    # Let unpack-mount-super.sh detect and unpack any supported super*.img files.
    "${FP_TOOLS_BIN_DIR}/unpack-mount-super.sh"

    echo >&2 "INFO: Symlinking radio files to their physical partition image names ..."
    _create_radio_symlinks "${RADIO_FILES[@]}"

    popd
}

extract_ota() {
    local -a extra_args=()
    if [ -n "${SOURCE_BUILD_DIR}" ]; then
        extra_args+=(--input_dir "${SOURCE_BUILD_DIR}")
    fi
    echo >&2 "INFO: Extracting OTA payload.bin ..."
    set -x
    ota_extractor --payload "${PAYLOAD_BIN}" "${extra_args[@]}"
    set +x
}


check_tools
parse_args "$@"
prepare_source
extract_ota
