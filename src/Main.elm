module Main exposing (main)

import Browser
import Html exposing (Attribute)
import Html.Attributes exposing (classList)

type alias Model
    = { }

type Msg
    = Noop ()

main : Program () Model Msg
main
    = Browser.document {
        init = init,
        update = update,
        view = view,
        subscriptions = subs
    }

init : () -> (Model, Cmd Msg)
init () = (Model, Cmd.none)

update : Msg -> Model -> (Model, Cmd Msg)
update msg model = (model, Cmd.none)

subs : model -> Sub Msg
subs _ = Sub.none

view : Model -> Browser.Document Msg
view model
    = Browser.Document "Elm Demo" []

cls : List String -> Attribute msg
cls
    = List.map (\c -> (c, True))
    >> classList
