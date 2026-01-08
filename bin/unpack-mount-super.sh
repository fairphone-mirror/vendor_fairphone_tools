#!/bin/bash

set -e
set -u

if [ -n "${OTATOOLS_DIR:-}" ]; then
    export PATH="${OTATOOLS_DIR}/bin:${PATH}"
fi

LOGICAL_IMAGES_SUFFIX="_a.img"
SUPPORTED_IMAGES=(
    system
    system_ext
    system_dlkm
    product
    vendor
    vendor_dlkm
    odm
)

usage() {
    cat >&2 << EOF
Usage: $0 [SUPER_IMAGE...] [--mount MOUNT_ROOT] [--extract EXTRACT_ROOT]

Extract super.img partitions on Fairphone devices.

Extract virtual partition contents from a super.img. This script will first unsparse a super.img
and write to super.img.raw. Then it will use lpunpack to extract the virtual partition images. It
will create symlinks from to those virtual partition images next to the location of the super.img.
Finally, optionally this script can mount or extract contents of the virtual partition images.

Without extra parameters, the script will pick super.img or super.img.raw from the current working
directory, extract it and create symlinks in the current folder to the virtual partition images.

Optional parameters:
    SUPER_IMAGES: Path to a sparse super.img or raw image super.img.raw. Can be empty to pick from
        current working directory. For retrofitted split super image setup, specify multiple super
        images.
        For retrofitted split super partitions: Make sure to list the super images in the correct
        order, typically: "super_system.img super_vendor.img super_product.img".

    MOUNT_ROOT: Mount virtual partition images under this folder. Requires sudo access.

    EXTRACT_ROOT: Use \`ext2rd\` to extract the virtual partition images in this folder.
        See https://github.com/nlitsme/extfstools
EOF
}

check_tools() {
    local -ra required_tools=(lpunpack simg2img)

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

parse_args() {
    MOUNT_ROOT=
    EXTRACT_DIR=
    SUPER_IMAGES=()
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -m|--mount)
                MOUNT_ROOT="$2"; shift 2
                ;;
            -e|--extract)
                EXTRACT_DIR="$2"; shift 2
                ;;
            -*)
                echo >&2 "ERROR: Unknown option $1"
                usage
                exit 1
                ;;
            *)
                SUPER_IMAGES+=("$1"); shift
            ;;
        esac
    done
    if [ "${#SUPER_IMAGES[@]}" -eq 0 ]; then
        if [ -f super.img.raw ]; then
            SUPER_IMAGES=(super.img.raw)
        elif [ -f super.img ]; then
            SUPER_IMAGES=(super.img)
        elif [ -f super_system.img.raw ] && [ -f super_vendor.img.raw ] && [ -f super_product.img.raw ]; then
            SUPER_IMAGES=(super_system.img.raw super_vendor.img.raw super_product.img.raw)
        elif [ -f super_system.img ] && [ -f super_vendor.img ] && [ -f super_product.img ]; then
            SUPER_IMAGES=(super_system.img super_vendor.img super_product.img)
        else
            echo >&2 "ERROR: Cannot find suitable super.img[.raw]"
            exit 1
        fi
    fi
    declare -rg MOUNT_ROOT
    declare -rg EXTRACT_DIR
    declare -rga SUPER_IMAGES

    IMAGES_DIR="$(dirname "${SUPER_IMAGES[0]}")"
    declare -rg IMAGES_DIR
    # Set unpack folder name based on main super image name, but always strip .raw suffix to end up
    # with the same name on initial run and later runs with .raw already exists.
    declare -rg UNPACK_DIR="${SUPER_IMAGES[0]%*.raw}_lpunpack"
}

_get_raw_super_image() {
    local super_image="$1"
    if file --brief "${super_image}" | grep -qFe 'Android sparse image'; then
        local -r raw_image="${super_image}.raw"
        if ! [ -f "${raw_image}" ]; then
            echo >&2 "INFO: Converting sparse super image to raw: '${super_image}' -> '${raw_image}'"
            simg2img "${super_image}" "${raw_image}"
        fi
        super_image="${raw_image}"
    fi

    realpath "${super_image}"
}

get_raw_super_images() {
    local super_image
    RAW_SUPER_IMAGES=()
    for super_image in "${SUPER_IMAGES[@]}"; do
        super_image="$(_get_raw_super_image "${super_image}")"
        RAW_SUPER_IMAGES+=("${super_image}")
    done
    declare -rg RAW_SUPER_IMAGES
}

determine_images() {
    local likely_package_name
    likely_package_name="$(basename "$(dirname "${PWD}")")"
    local -r likely_device_name="${likely_package_name:0:3}"
    case "${likely_device_name}" in
        FP3) SUPPORTED_IMAGES=(system system_ext product vendor odm) ;;
        FP4) SUPPORTED_IMAGES=(system system_ext product vendor odm) ;;
        FP5) SUPPORTED_IMAGES=(system system_ext product vendor odm) ;;
    esac
    echo >&2 "Considering virtual partitions ${SUPPORTED_IMAGES[*]}"
}

unpack_if_needed() {
    mkdir -pv "${UNPACK_DIR}"
    local have_all_unpacked=true
    local img
    for img in "${SUPPORTED_IMAGES[@]}"; do
        if ! [ -f "${UNPACK_DIR}/${img}${LOGICAL_IMAGES_SUFFIX}" ]; then
            echo >&2 "INFO: Missing at least unpacked ${img}. Running lpunpack."
            have_all_unpacked=false
            break
        fi
    done

    # When dealing with retrofitted split super images, the additional images MUST be listed first
    # via -i/--image. After then the positional argument for the main super image must follow.
    local -a additional_super_images=("${RAW_SUPER_IMAGES[@]}")
    unset "additional_super_images[0]"
    local -a unpack_image_args=()
    local additional_super_image
    for additional_super_image in "${additional_super_images[@]}"; do
        unpack_image_args+=("--image=${additional_super_image}")
    done
    unpack_image_args+=("${RAW_SUPER_IMAGES[0]}")

    if [ "${have_all_unpacked}" = false ]; then
        lpunpack "${unpack_image_args[@]}" "${UNPACK_DIR}"
    fi
}

mount_or_extract_and_symlink() {
    local img
    local unpack_dirname
    unpack_dirname=$(basename "${UNPACK_DIR}")
    for img in "${SUPPORTED_IMAGES[@]}"; do
        local img_file_name="${img}${LOGICAL_IMAGES_SUFFIX}"
        local link_name="${img}.img"
        if [ -e "${link_name}" ] && ! [ -L "${link_name}" ]; then
            echo >&2 "ERROR: Target file already exists and is not a symbolic link: ${link_name}"
            exit 1
        fi
        ln -svf "${unpack_dirname}/${img_file_name}" "${IMAGES_DIR}/${link_name}"
        if [ -n "${MOUNT_ROOT}" ]; then
            local mount_point="${MOUNT_ROOT}/${img}"
            sudo umount "${mount_point}" || true
            sudo mkdir -pv "${mount_point}"
            sudo mount -v -t ext4 -o loop,ro,offset=0x0 "${UNPACK_DIR}/${img_file_name}" "${mount_point}" || {
                echo >&2 "INFO: Mounting ${img} failed. Doesn't exist on this device?"
                sudo rmdir -v "${mount_point}"
            }
        elif [ -n "${EXTRACT_DIR}" ]; then
            local extract_sub_dir="${EXTRACT_DIR}/${img}"
            mkdir -pv "${extract_sub_dir}"
            ext2rd "${UNPACK_DIR}/${img_file_name}" "./:${extract_sub_dir}"
        fi
    done
}


check_tools
parse_args "$@"
get_raw_super_images
determine_images
unpack_if_needed
mount_or_extract_and_symlink
