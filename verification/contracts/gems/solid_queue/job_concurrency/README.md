# Job concurrency

Solid Queue installs a class method on the job base. The locked engine must
include the concern on the job hook. The booted base must have run the hook
and answer the method from that concern. A fresh job class receives all five
settings without running a job.

Only the keyword names and the need for a key are checked. The body stores
the values and chooses a conflict policy. It does not settle a type for
each value, so the values and result stay untyped. The certificate compares
the observed parameters and the written method. It assumes the application
does not replace the settings after boot.
