# The record inside a callback

A model registers a block with after_create or after_destroy.
Active Support runs the block with the record as self. The model
class remains self outside the block.

Look for a direct registration without arguments or block parameters.
Leave a mixed set of registrations and a local replacement alone.
The application must keep the Rails registration and callback runner.

The observation compares object identity after saving and destroying
a parcel. The certificate checks the block receiver for each hook.
