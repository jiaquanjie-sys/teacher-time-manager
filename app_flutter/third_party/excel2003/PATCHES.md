# Local fixes to excel2003 1.0.0 (MIT)

Preserve CONTINUE record offsets when collecting BIFF records. Parse SST text
using the encoding flag at each character continuation; do not consume such a
flag when a new string, rich-text runs or phonetic data starts in a continuation.
Reject truncated strings instead of returning partially decoded data.

Specification: https://learn.microsoft.com/en-us/openspecs/office_file_formats/ms-xls/173d9f51-e5d3-43da-8de2-be7f22e119b9

Regression tests live in ../../test/xls_continuation_test.dart and
../../test/spreadsheet_matrix_test.dart. The private reported workbook is tested
via TTM_SCHOOL_XLS_REGRESSION and is not bundled with the application.
