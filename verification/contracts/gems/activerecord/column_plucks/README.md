# Column plucks

`pluck` on a model, its relation, its collection, and its relation after a left join takes the model's columns by name. One column gives an Array of the column's type. Two columns give an Array of pairs in the order asked for, the same column twice included, and a column with no value is nil inside the pair. Three or more columns give an Array of untyped rows. A column no type is read for, such as a float, plucks untyped values.

The class and a relation read the table's rows, so they take the types of the sheet's `stored` table where a contract before narrowed them ([plucked_columns](../plucked_columns/README.md)). A collection maps its loaded records, which can be built and not saved, so it keeps the column's own type.

## What it stands on

- `activerecord`: `Calculations#pluck` casts each plucked value with the column's type (`type_cast_pluck_values`).
- `column_plucks_conformance.rb` plucks on a table of its own in memory: one column, two columns in each order, the same column twice, three columns, and a pair with a column that holds no value.

## Boundary

- Runs at `model_members`, after [joined relations](../joined_relations/README.md), and writes to the `:pluck` slot of each sheet: the class (unless the model defines `pluck` on its class), the relation, the collection, and the relation after a left join. The left join's own arms (`left_arms`, the other table's id) come from the joins contract, which puts them on the sheet.
- `ColumnPlucks.lean` decides that the overloads of the class, the relation, and the collection are each column alone, each ordered pair, and the untyped row, in the order the rule writes them (`pluckWritten`).
