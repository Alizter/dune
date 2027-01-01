Foreign Archives
----------------

.. versionadded:: 2.0

Foreign archives are a way to link archives that are separately compiled.

They are particularly useful when embedding a library written in a foreign
language and/or built with another build system. See :ref:`foreign-sandboxing`
for more details.

To use this feature, use the ``foreign_archives`` field of the corresponding
``library`` or ``executable`` stanza. For example:

.. code:: dune

   (library
    (name lib)
    (foreign_stubs (language c) (names src1 src2))
    (foreign_stubs (language cxx) (names src3) (flags -O2))
    (foreign_archives arch1 some/dir/arch2))

Here, in addition to :doc:`foreign-stubs`, we also specify foreign archives
``arch1`` and ``arch2``, where the latter is stored in a subdirectory
``some/dir``.

You can build a foreign archive manually, e.g., using a custom ``rule`` as
described in :ref:`foreign-sandboxing`, or ask Dune to build it via the
:doc:`dune/foreign_library` stanza:

.. code:: dune

   (foreign_library
    (archive_name arch1)
    (language c)
    (enabled_if true)
    (names src4 src5)
    (extra_objects obj1)
    (include_dirs headers))

Dune compiles the C sources ``src4`` and ``src5``, tracks headers in
``headers``, and packages the resulting object files with ``obj1.o`` in
``arch1``. The archive is typically named ``libarch1.a`` for static linking
and ``dllarch1.so`` for dynamic linking. Multiple OCaml libraries and
executables can refer to the same archive.

By default, Dune builds and installs both the static (``lib*.a``) and dynamic
(``dll*.so``) versions of a foreign archive. To statically link all foreign
archives into the runtime system instead (so no ``dll*.so`` is produced), set
``(disable_dynamically_linked_foreign_archives true)`` in your
:doc:`/reference/dune-workspace/context`.

As in the :doc:`dune/library` stanza, you can replace ``true`` in
``enabled_if`` with a condition. To read object names from a file instead
of listing ``obj1`` directly, use the :doc:`/reference/ordered-set-language`
form ``(extra_objects (:include objects))``, where ``objects`` is the file.

Since Dune 3.27, a single archive can contain sources in multiple languages by
using ``languages`` instead of ``language``:

.. code:: dune

   (foreign_library
    (archive_name mixed)
    (languages c cxx)
    (names c_part cpp_part))

This compiles ``c_part.c`` as C and ``cpp_part.cpp`` as C++, packaging both
objects into the ``mixed`` archive. Link it using ``(foreign_archives mixed)``.
Source selection and compilation flags follow the same rules as for mixed
:doc:`foreign-stubs`.

When linking a static archive, ``foreign_archives`` does not add the C++
runtime to the final link. If the archive needs it, supply the appropriate
runtime flags in the executable's ``link_flags`` or the OCaml library's
``c_library_flags``.
