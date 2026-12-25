; extends

(header "export" @keyword.import)
(header "inputs" @keyword.import)
(export_statement "export" @keyword.import)
(export_statement id: (ident) @variable)
(let_statement id: (ident) @variable)
(import_statement path: (ident) @module)
(import_argument id: (ident) @variable.parameter)
(with_list "with" @keyword)
