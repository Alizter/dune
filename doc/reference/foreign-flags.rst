Flags in Foreign Code
---------------------

Depending on the :doc:`dune-project/use_standard_c_and_cxx_flags` option,
the base ``:standard`` set of flags for C will contain only ``ocamlc_cflags`` or
both ``ocamlc_cflags`` and ``ocamlc_cppflags``.

There are multiple levels where one can declare custom flags (using the
:doc:`ordered-set-language`), and each level inherits the flags of the previous
one in its `:standard` set:

- In the global :doc:`dune-workspace/env` definition of a
  :doc:`dune-workspace/index` file
- In the :doc:`per-context env <dune-workspace/context>` definitions in a
  :doc:`dune-workspace/index` file
- In the :doc:`dune/env` definition of a :doc:`dune/index` file
- In a :doc:`foreign_stubs <foreign-stubs>`, :doc:`foreign_library
  <foreign-archives>` or :doc:`extra_objects <extra-objects>` field of an
  executable or a library.

The ``%{cc}`` :doc:`variable <../concepts/variables>` will contain the flags
from the first three levels only.

For example, to add a flag to all C stubs in the ``dev`` profile, write:

.. code:: dune

   (env
    (dev
     (c_flags (:standard -DMY_DEBUG_STUBS))))

To add flags only to one ``foreign_stubs`` field, write:

.. code:: dune

   (library
    (name mylib)
    (foreign_stubs
     (language c)
     (names mystubs)
     (flags (:standard -DMYLIB_STUBS))))

If the flags come from a generated file, for example from a
``dune-configurator`` script that queried ``pkg-config``, include them with
``(:include ...)``:

.. code:: dune

   (library
    (name mylib)
    (foreign_stubs
     (language c)
     (names mystubs)
     (flags (:standard (:include c_flags.sexp))))
    (c_library_flags (:standard (:include c_library_flags.sexp))))

Mixing Source Languages
^^^^^^^^^^^^^^^^^^^^^^^

Since Dune 3.27, ``foreign_stubs`` and ``foreign_library`` can select multiple
languages with ``(languages c cxx)``. Their ``flags`` apply to every selected
source, but ``:standard`` supplies each source's own language defaults, not a
combination of the C and C++ flags.

For example, keep language-specific options in the environment and share
options that apply to both languages in ``flags``:

.. code:: dune

   (env
    (_
     (c_flags :standard -std=c11)
     (cxx_flags :standard -std=c++17)))

   (library
    (name mylib)
    (foreign_stubs
     (languages c cxx)
     (names c_stubs cpp_stubs)
     (flags :standard -O2)))

Here, ``c_stubs.c`` is compiled with ``-std=c11`` and ``-O2``, while
``cpp_stubs.cpp`` is compiled with ``-std=c++17`` and ``-O2``. Omitting
``:standard`` from ``flags`` replaces the inherited defaults for each language.
Use separate ``foreign_stubs`` fields when different sources need different
compilation flags within the same language.

Compilation flags do not set linker flags. With
:doc:`dune-project/use_standard_c_and_cxx_flags` enabled, listing ``cxx`` in
``foreign_stubs`` also requests the usual C++ runtime linker defaults, even if
``names`` selects no C++ sources. When Dune infers the languages instead, it
requests those defaults only if it finds a C++ source among the selected
stubs. These defaults are part of ``:standard`` in an executable's
``link_flags`` or an OCaml library's ``c_library_flags``.
