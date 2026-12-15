# Route parameters

A read of a path segment: `params[:id]` in `ParcelsController#show`, where every route to `show` is `parcels/:id`.

## What it writes

- For each controller that strong_parameters stands on and whose reads of a key all hold, an interface with a `[]` that gives `::String` for that key, as a Symbol or a String, and `ActionController::parameter_value` for any other key, and `def params` on the controller that returns `ActionController::Parameters` with that interface.
- A read holds where every route that reaches its method gives the key as a required segment of its path, and nothing on the way writes the key.
- A controller's `params` is its own where it has typed keys, and its nearest ancestor's otherwise. So a key is typed on a class only where every read of it in each descendant that keeps that `params` holds too.
- A controller that defines `params` itself, a key that is no plain name, and a key read with no literal stay as they were.

## What reaches a read

`route_reach.rb` reads the application's files with Prism. A method is reached by the routes of:

- each action that it is, on each class the route dispatches to;
- each action a filter runs it on, after `only:` and `except:`, and each action for a name in a filter's block or condition;
- every action, for a name in a class body (`helper_method`, `rescue_from ... with:`, `layout`), for a name in a module of the application that the class includes, for a method that a library ancestor also defines (a hook, which the library may call by name), and for a name that a view or a helper calls on `controller`;
- each action that reaches a method that calls it on self, or names it with a symbol.

A read stays wide in every class where:

- a route takes its controller or its action from the path, or a route runs a block or a controller's `action` that the routes do not name;
- a view calls its controller with `send` or another name its text does not give;

and for the actions of a class whose chain writes params (`params[...] =`, `params.merge!`, `self.params =`, a write to the request's parameters), calls `send`, `process`, or `instance_exec` with a name its text does not give, includes a module of the application that is not among the files it reads, or wraps its parameters in the key.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack: `Journey::Router#recognize` puts each matched segment into the path parameters as a String; `Http::Parameters#parameters` merges the path parameters last, over the body and the query; params wrapping merges one hash under its key over them; and `StrongParameters#params` and `Parameters#[]` read them unchanged.
- `route_parameters_conformance.rb` runs in the application of the run (`on: :application`). It sends requests through a made-up route set: a required segment reaches `params` as a String over a query key, a form body key, and a JSON body key of the same name, also where params wrapping runs; an escaped segment is a String; and an optional segment left out reads nil. Then it reads the routes of the booted application and of each engine it mounts, the class each route dispatches to, the classes and modules of the application among that class's ancestors, the methods of the application that a library ancestor also defines, and the key each class wraps its parameters in. It reads and writes no database.

## Why it is right

`RouteParameters.lean` models the parameters of a request as Rails merges them, with the later key over the earlier. `required_segment_is_text` proves, for every request, that a key the route's path names is text in the merged parameters, whatever the body and the query hold.
The checker `accepts` takes the keys the written signatures type on each class and each read under that class's `params`, with the required segments of each route that reaches it. `typed_read_is_segment` proves that a read the accepted signatures type runs only on routes that give its key. `certify` in `route_parameters.rb` decodes the keys from the written `[]` overloads, so a key the RBS alone adds is refused.

`examples` reads a typed key on the first typed class as a String, refuses it as an Integer, and reads another key as `parameter_value`.

## What it assumes

- A library calls a method of a controller by name only where one of its own modules or classes defines that name.
- A controller of a gem that inherits a controller of the application defines the actions its routes name.
- A Rack application mounted in the routes that is no engine runs no controller of the application.
- No code outside the controllers, their views, and the modules the controllers include writes the parameters of a request.
