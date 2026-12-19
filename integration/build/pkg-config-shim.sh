#!/usr/bin/env bash
# 极简 pkg-config 替身：本机没有 pkg-config，CMake 的 FindPkgConfig 只需要
# version/exists/cflags/libs/modversion 这几类查询。依赖库都在 $PREFIX 下。
# 用法：PKG_CONFIG_EXECUTABLE=此脚本 cmake ...
PREFIX="${PKG_PREFIX:-$HOME/build/musl-deps/sysroot}"
args="$*"

case "$args" in
  *--version*)            echo "0.29.2"; exit 0 ;;
  *--variable=prefix*)    echo "$PREFIX"; exit 0 ;;
  *--variable=*)          exit 0 ;;
  *--modversion*)         echo "0.18"; exit 0 ;;
  *--exists*)             exit 0 ;;
  *--cflags-only-I*)      echo "-I$PREFIX/include -I$PREFIX/include/json-c"; exit 0 ;;
  *--cflags*)             echo "-I$PREFIX/include -I$PREFIX/include/json-c"; exit 0 ;;
  *--libs-only-L*)        echo "-L$PREFIX/lib"; exit 0 ;;
  *--libs-only-l*)
      # 取查询的模块名作为库名
      for a in "$@"; do
        case "$a" in -*|--*|"") ;; *) echo "-l${a#lib}"; break ;; esac
      done
      exit 0 ;;
  *--libs*)
      for a in "$@"; do
        case "$a" in -*|--*|"") ;; *) echo "-L$PREFIX/lib -l${a#lib}"; break ;; esac
      done
      exit 0 ;;
  *) exit 0 ;;
esac