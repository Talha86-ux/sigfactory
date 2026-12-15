# A custom cop inherits add_offense

A fresh subclass in the locked bundle must see the public method on
RuboCop::Cop::Base with one required argument, optional message and severity
keywords and a block parameter. The registry may record the subclass.
Duplicate locations can change the result, so the result stays untyped.

The skeleton reader may use that base for a class whose body it can read.
It still checks the namespace, mixins and macros. This assumes the application
does not replace the gem's constants or methods. No cop runs on an application.
