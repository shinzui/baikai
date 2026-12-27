-- Keep this record self-contained so installing the upgrade works with
-- an empty Dhall cache and no access to the remote schema.
{ allowedTools = Some [ "Bash(cabal build all --enable-tests --offline)" ]
, baseModules =
    [] : List
           { module : Text
           , source : Optional Text
           , vars : List { name : Text, value : Text }
           }
, description = Some
    "Upgrade Haskell consumers of Baikai across breaking releases"
, files = [] : List { description : Optional Text, src : Text }
, launch =
    None
      { effort : Optional Text
      , mode : Optional Text
      , model : Optional Text
      , provider : Optional Text
      }
, migrations =
  [ { entails = [] : List { blueprint : Text, from : Text, to : Text }
    , from = "0.11.0.0"
    , prompt = ./migrations/0.11.0.0-to-0.12.0.0.md as Text
    , to = "0.12.0.0"
    }
  ]
, name = "baikai-upgrade"
, prompt = ./prompt.md as Text
, prompts =
    [] : List
           { choices : Optional (List Text)
           , text : Text
           , var : Text
           , when : Optional Text
           }
, tags = [ "haskell", "baikai", "migration" ]
, vars =
    [] : List
           { default : Optional Text
           , description : Optional Text
           , name : Text
           , required : Bool
           , type : Text
           , validation : Optional Text
           }
, version = Some "0.1.0"
, versionProbe = None Text
}
