let Entry =
      { name : Text
      , version : Optional Text
      , path : Text
      , description : Optional Text
      , tags : List Text
      }

in  { repoName = "baikai"
    , repoDescription = Some "Upgrade guidance for Baikai consumers"
    , modules = [] : List Entry
    , recipes = [] : List Entry
    , blueprints =
      [ { name = "baikai-upgrade"
        , version = Some "0.1.0"
        , path = "blueprints/baikai-upgrade"
        , description = Some "Upgrade Haskell consumers of Baikai across breaking releases"
        , tags = [ "haskell", "baikai", "migration" ]
        }
      ]
    , prompts = [] : List Entry
    }
