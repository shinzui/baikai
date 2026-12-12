-- | CAP-11, docs/capabilities/reasoning-effort-control.md.
module Shape.Cap11 (shape, persistentShape) where

import Baikai hiding (model)
import Baikai.Models.Generated (openai_gpt_6_3_astra)
import Control.Lens ((&), (.~))
import Data.Generics.Labels ()
import Shape.Fixtures (ctx, model)

shape :: IO Response
shape = do
  -- BEGIN CAP-11
  let opts = emptyOptions & #thinking .~ Just ThinkingHigh
  completeRequest model ctx opts

-- END CAP-11

persistentShape :: IO Response
persistentShape = do
  let opts = emptyOptions & #thinking .~ Just ThinkingPersistent
  completeRequest openai_gpt_6_3_astra ctx opts
