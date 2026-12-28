# AMT Extended+

A track building toolbox for the MTA:SA map editor. It is based on Arezu's Mapping Toolbox and this repository is a
fork of [AMT Extended](https://github.com/Farlezz/amt_extended).

The code base is the one of gute_amt, not the refactored one of AMT Extended. Some ideas of AMT Extended were written
again for it: tilted loops, the preview of the duplicator, names on the direction pictures and special directions for the
models 7657 and 982. The code of AMT Extended is still in the history of this repository.

## Windows

Press F7 to open the toolbox and use the arrows to change the window.

- **Generator**: loops and wallrides, like in AMT. *Loop tilt* turns the whole loop to the side.
- **Duplicator**: repeats the step from one element to another. *Follow the arc* continues bends.
- **Curve**: fills the way between a start shade and an end shade along a curve that is pulled with the mouse.
  - *Multiplier*: more shades in between
  - *Rotate shades* / *Twist shades*: turn the shades with rings in the map
  - *Banking*: lean into the bend
  - *Continue*: the end shade becomes the next start shade, without a kink
  - *Edit curve*: click on a shade between start and end of a generated curve to change the curve later. The settings are saved in the map
- **Along the curve**: repeats an object beside the start shade up to the end shade, on one or both sides.
- **Recorder**: records a drive in the test mode, goes through it and puts a shade under the car.

## Keys and commands

| Input | What it does |
| --- | --- |
| F7 | open and close the toolbox |
| N | start or restart recording while driving, otherwise play and pause |
| M | stop |
| Ctrl+Z, `/des` | undo everything that was generated in one go |

The button *Old design* switches between the dark design and the old one.

## Installation

1. Put the files into a folder `amt_extended_plus` in the resources of the server. The name must not contain a `+`.
2. `refresh`, then `start amt_extended_plus`
3. Do not run it together with another version of AMT, they use the same keys and events.

It needs the resources `editor_main`, `edf` and `move_keyboard` of the MTA map editor.

## Credits

- **Original AMT** by ~pS|Arezu (code) and ~pS|Rextox (graphics)
- **gute_amt** by Zeet
- **AMT Extended** by farlezz, tested by Corrupt

Arezu about the license of AMT: *"You are free to edit this 'spaghetti' code if you include credits."*
Keep the credits if you use or change this.
