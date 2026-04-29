# Carousel Layouts

I originally wanted this for a very selfish reason: chats.

A lot of my day is spent in windows that all look suspiciously similar. Discord. Teams. Outlook. WhatsApp. Sometimes a browser with Slack or webmail open as well. And they all follow roughly the same pattern: the useful part is not just the active conversation, but also the sidebar. That is where the unread state lives. That is where the “what needs my attention?” signal lives. That is where the context is.

Traditional tiling gives each of those windows either too much room or too little. Accordion gets closer, but it still hides a lot of the very information I want to keep visible. What I really wanted was a way to keep one window large and usable, while still exposing just enough of the others to keep their sidebars, tabs, or corners visible.

That is what led to this.

After using it for a while, I think it is genuinely useful, not just a personal experiment. So I cleaned it up and I’d like to upstream it.

**Disclaimer:** this was built with AI assistance, but I reviewed everything and I stand behind every line of code that changed. I made all implementation choices listed below consciously, and all business logic was reviewed and refactored by me. I also tried to make sure the changes follow the repository conventions everywhere. If anything slips through, I’ll be happy to fix it.

## Introducing The Carousel Layout

This PR introduces carousel layouts: overlapping tiling layouts where one window stays in front, while the others remain partially visible behind it.

The point is not just to stack windows in a cute way. The point is to preserve meaningful context.

Many applications already put their most useful overview information near an edge:

- chat apps put conversations and unread indicators in a sidebar
- mail and ticketing tools put folders, queues, and counts on the left
- browsers expose tabs and sometimes sidebars at the top or top-left
- editors often keep useful secondary context on the right

A carousel makes those edges stay visible without shrinking every window into something barely usable.

That makes it a useful alternative to accordion:
- accordion is great when you want a strong “one active thing” model
- carousel is better when you want one active thing, but still want to see what the others are

In practice, that means you can keep quite a few windows on a workspace, keep them fairly large, and still retain a good overview of what is there.

A few examples where this works well:

- `l_carousel` for chat applications
  - shows the left sidebar of each app, so unread lists stay visible

- `t_carousel` or `tl_carousel` for browsers
  - keeps tabs visible, and in the corner variants can also preserve useful sidebar/navigation context

- `r_carousel` for editors and IDEs
  - useful when the right edge contains previews, inspectors, or minimaps

- `tl_carousel` / `tr_carousel` / `bl_carousel` / `br_carousel` for apps where corners are the most informative part
  - this turns out to be more useful than it sounds

Here is the concrete use case that originally motivated the feature: several chat and inbox-style applications on one workspace, with the active window kept large while the useful sidebars of the others remain visible.

**Screenshot: anonymized chat workspace in carousel layout**

![Anonymized chat workspace in carousel layout](../assets/chat-carousel-example.png)

_WhatsApp, Outlook, Discord, and Teams arranged in a left-oriented carousel, showing how several “what needs my attention?” sidebars can remain visible at once while the front window stays fully usable._

For reference, these are the carousel direction variants introduced in this PR:

![Carousel layout direction reference](../assets/carousel-layout-reference.png)

## Implementation Choices

- Carousel direction naming:
  - I chose names by exposed edge/corner.
  - Example:
    - `tl_carousel` means hidden windows expose their top-left corners.
    - similarly, `l_carousel` exposes left strips, `t_carousel` exposes top strips, etc.
  - This is an explicit naming choice and should be called out.

- Padding model:
  - I implemented shared fallback padding plus axis-specific padding:
    - `carousel-padding`
    - `carousel-padding-horizontal`
    - `carousel-padding-vertical`
  - I did not implement this per workspace or per container, because that would not match how accordion is currently configured.
  - That said, my preference would actually be to support this per workspace, and I’m open to implementing that if the maintainer agrees.

- Native z-order restacking:
  - Carousel stacking required explicit native restacking to make the visual overlap correct.
  - I used `AXRaise`-based restacking rather than full native focus, because full native focus has stronger side effects.

- Self-induced macOS event suppression:
  - Repeated `AXRaise` calls trigger `AXFocusedWindowChanged` observer callbacks, even when those callbacks do not represent authoritative native focus changes.
  - I added a suppression registry for self-induced macOS events and used it to suppress the expected `AXFocusedWindowChanged` callbacks caused by our own `AXRaise` calls before they schedule refreshes.
  - Reason for choosing this:
    - localized
    - understandable
    - reusable for similar future cases
  - Alternative considered:
    - changing refresh scheduling so an in-flight refresh is never replaced immediately, and new refresh requests only run after the current one finishes
  - I did not choose that because the consequences felt broader and harder to reason about, but I’m open to implementing it if the maintainer prefers that approach.

- Carousel interaction vs boundary semantics:
  - A carousel has no natural edge, so normal directional `focus` / `move` semantics conflict with “leave the container” behavior.
  - To avoid forcing one opinionated behavior on all users, I added:
    - `focus --on-carousel rotate|leave`
    - `move --on-carousel rotate|leave`
  - Defaults:
    - `focus`: `rotate`
    - `move`: `leave`
  - `rotate` keeps carousel-local behavior.
  - `leave` skips carousel-local handling and continues with the normal outward/boundary logic.
  - This gives users a few viable ways to use the feature:
    - use the mouse only, and just click windows to bring them to the front
    - use the keyboard for rotation, while accepting that escaping the container is a bit less direct
    - potentially use an explicit parent-selection mechanism, similar to i3’s `mod+a`, if that direction fits AeroSpace’s philosophy
  - I don’t know whether that last option fits AeroSpace philosophically, but if the maintainer is interested, I’d be willing to implement it.
