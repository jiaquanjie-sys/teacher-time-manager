# third_party

`sqlite-autoconf-3520000` 是 SQLite amalgamation（与 `sqlite3_flutter_libs` 0.5.x 所用版本一致）。

Windows CMake 通过 `FETCHCONTENT_SOURCE_DIR_SQLITE3` 使用本目录，避免构建时访问 sqlite.org。
更新版本时：下载对应 `sqlite-autoconf-*.tar.gz`，解压替换本目录，并同步 `windows/CMakeLists.txt` 中的路径。
