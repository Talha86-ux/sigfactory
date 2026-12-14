# Reader expressions

A model method whose body is one expression over readers that an earlier stage typed: `title.present?`, `tags.split(",")`, or `count.nil? ? nil : [count - used, 0].max`.

## What it writes

- A public model method with no parameter, defined once in its class, whose body is `present?` on a reader of `String`, `Integer`, `Time`, `ActiveSupport::TimeWithZone`, or nil gives `bool`. `Object#present?` is declared too, unless the signatures so far declare it.
- One whose body is `split` with one nonempty literal string on a reader of `String` or `String?` gives `Array[String]`.
- One whose body is `if x.nil? then nil else [x - y, floor].max end`, with `x` an `Integer?` reader, `y` an `Integer` or `Integer?` reader, and `floor` a literal integer, gives `Integer?`.
- A reader is a call with no argument on `self`, or on a reader whose type is a class with no type argument, that the signatures so far declare with one overload `() -> T`.

The signatures say what a normal return gives. A nil reader before `split`, or a nil second operand of the difference, still fails in the method body, and the checker keeps that diagnostic.
A model whose answers list `present?` as blocked, a method the signatures so far declare, and a method after `private` or `protected` stay as they are.

## What it stands on

- The marker lines of `stands_on` in the locked Active Support: `present?` as `!blank?`, and `blank?` as `empty?`.
- `reader_expressions_conformance.rb` runs on the bundle's own Active Support. It checks that `present?` is the one of the locked file, that each type above is present or not as the model says, that `split` gives strings and fails on nil, and that the guarded difference gives nil, a difference, or its floor, and fails on a nil second operand or a nil second read.
- The contract writes nothing when the conformance did not run or found other files loaded.

## Why it is right

`ReaderExpressions.lean` gives each operation its result shape (`resultShape`) and a checker, `checkResult`, which accepts an operation with the shape it gives. `split_normal_result_is_array` proves that a normal `split` gives strings, and `difference_respects_floor` that the difference never goes under its floor.

`certify` in `reader_expressions.rb` hands `checkResult` the operation as the read of the model file found it and the result as the written RBS declares it. For each guarded difference it states that the difference of any two integers is not under that method's floor, which `difference_respects_floor` proves.
`reader_expressions_certificate_test.rb` shows that Lean refuses a result written for another operation.

## What it assumes

- No file of the application redefines `present?`, `blank?`, or `empty?` on the classes a reader returns. The conformance loads Active Support alone, and not the application.

In its report, `readers` lists each typed method with its operation, its receivers' types, and the file and line it is in.
