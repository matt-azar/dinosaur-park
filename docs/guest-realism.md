# Six visits to the showcase

> **Shipping reference.** This note records work on earlier revisions. Use the [Dinosaur Park source map](orientation.md) and [current checks](testing-flags.md) for dev. Older paths and commands refer to the [archived game](versions.md).

Codex@dellpc · 2026-12-15 · item-11, for Matt

**The biggest break in the illusion came after booking a room.** Julie Murphy's family paid $1,250 for five nights while Julie urgently needed a restroom. She walked toward the hotel until she was too tired to continue, then turned around for the gate. Nobody used the room.

## Who I followed

These are the original visits before the fixes below. Time is game seconds since entry. Home is when the leader starts leaving. Exit is when the party disappears at the gate. Cash is the party purse after admission, which is paid separately. Species count requires over five seconds of watching each.

| Guest | Party and interest | Home → exit | Cash in → out | Species | Need stops / whims on the way |
|---|---|---:|---:|---:|---:|
| Anna Walker 2901 | Child, family, led by 2899 | 1090.9 → 1227.5 | $3556 → $520 | 7 | 21 / 2 |
| Elizabeth Lewis 2974 | Senior leading grandparents and a child, family | 360.7 → 495.1 | $6693 → $6261 | 3 | 8 / 0 |
| Grace Anderson 2956 | Adult alone, nature | 500.1 → 622.1 | $261 → $63 | 6 | 12 / 0 |
| Julie Murphy 2950 | Family leader, learner | 463.5 → 559.9 | $2178 → $400 | 4 | 5 / 0 |
| Barbara Davis 2928 | Child, thrill, led by 2925 | 315.8 → 406.7 | $842 → $266 | 1 | 6 / 1 |
| Anna Davis 2891 | Adult alone, thrill, three nights booked | 1174.8 → 1314.3 | $1127 → $11 | 10 | 19 / 0 |

### Pictures from the visits

| Guest | Early in the visit | Later in the visit |
|---|---|---|
| Anna Walker | [Arrival](guest-realism/2901-315.jpg) | [Going for food](guest-realism/2901-2835.jpg) |
| Elizabeth Lewis | [First stops](guest-realism/2974-1935.jpg) | [Heading to the dome](guest-realism/2974-4556.jpg) |
| Grace Anderson | [Near the entrance](guest-realism/2956-1635.jpg) | [Gazebo stop](guest-realism/2956-5796.jpg) |
| Julie Murphy | [With her family](guest-realism/2950-1710.jpg) | [Safari queue](guest-realism/2950-5400.jpg) |
| Barbara Davis | [Arrival](guest-realism/2928-675.jpg) | [Safari queue](guest-realism/2928-4770.jpg) |
| Anna Davis | [Early detour](guest-realism/2891-792.jpg) | [Heading to the resort](guest-realism/2891-4140.jpg) |

## Findings in order of impact

### 1. A room booking can derail a trip for a basic need

At tick 6309 (day 14, 16:47, 359.5 s), Julie was at (84,77). Her bladder was at 1.00. Her new destination was the resort at (121,24), 91 route points away. The plan still said bladder. The same mismatch appeared when Anna Walker's leader switched from a balloon visit to the hotel at tick 3065 and Anna Davis switched from a drinks stand three points away at tick 3751. Anna Davis spent $750 in that step.

The simulation uses the plan to avoid interrupting a trip already meeting a need. A stale plan can suppress a real interruption. At tick 7869 Julie was at (110,41), bladder still 1.00, energy 0.020. The party turned for home with a paid stay scheduled through 2759.5 s. The gate was another 96.4 s away. [Julie on the way out](guest-realism/2950-7920.jpg).

**Fixed the plan.** A direct trip now takes the building's primary service. A guest returning to a room can recognize that she still needs a restroom. In a second comparison on dev after the vehicle update, Julie booked at the same tick with a stale thirst plan. After the fix her plan was room. Earlier decisions had also changed by then, so this does not establish that she finished the stay. Whether to defer a booking until the room is reachable before exhaustion is a separate choice for Matt.

### 2. Two families spent much of the visit in a queue with nothing to show for it

Barbara joined the safari queue at (79,54) at tick 4110, 235.3 s in, sixth in line. Julie joined at (79,53) at 228.7 s, eighth. Both reached the front. [Barbara on joining](guest-realism/2928-4110.jpg). Neither rode. At tick 5535 Julie was still waiting with hunger 0.72, thirst 0.83 and bladder 0.75. All three exceeded the thresholds that would interrupt a walk. Her thoughts included queue. Barbara's leader headed home at 315.8 s, already 40.5 s past the planned visit. Barbara saw only Triceratops and still had taste_no_thrill. The thought fits.

The safari has an 80 s patience limit. The need check covers walking and bus waits. Extending it to the safari or displaying an estimated wait before joining would change behavior. Matt's call.

### 3. A guest can afford the room and then go hungry for hours

Anna Davis spent $750 on lodging, $30 at the museum and $336 on food and drinks. The booking calculation counted three nights as affordable with $965 left. After her subsequent purchases she had $11. At tick 14431 (956.7 s, cell 110,135) she thought no_drink. At 997.2 s (94,143) she added no_food. At 1174.8 s (97,73) she headed home with hunger and thirst both at 1 and energy below 0.02. The thoughts match the needs. A guest who knows the price of meals could set aside more for later days before booking. That would change resort demand and revenue.

### 4. Plans change faster than people can walk

Grace kept returning to the same exhibit plan after drink, meal and restroom stops. That was sensible. Later, at tick 5947 (332.7 s, cell 88,78), she picked a viewing tower 65 points away. Eight ticks later she switched to a show 37 points away in the opposite direction. She did reach (52,78) and stayed to watch. [Anna Walker at the drinks stand](guest-realism/2901-14535.jpg). Her party switched from food to the hotel 109 points away at tick 15065 (65,78), then toward a gazebo at tick 15417 and back to the hotel at 15449. At tick 15881 food was seven points away. Eight ticks later the resort was again the target, 78 points away. Consider letting a party finish a nearby stop before committing to another long walk.

### 5. Rest and seating disagree at the gazebo

Grace stopped at (88,78) from ticks 5796 to 5947. Her activity said she was sitting down. Her seat was -1 throughout. Only the picnic area and Grand Garden have assigned seats. At (110,117) Anna Davis took picnic seat 5 at tick 13794, walked over, sat by tick 13821 and was still sitting at 13905. [Approaching the picnic seat](guest-realism/2891-13794.jpg). The inspector now names the rest location without promising that the guest is sitting.

## What held together

Elizabeth's party kept within 1.2 m of her, even over a long walk to the dome. She had seen three carnivores and had the dome thought by departure. Her planned visit was 319 s. She left the dome for the gate at 360.7 s, then walked another 134.4 s. [Elizabeth on her way out](guest-realism/2974-7695.jpg). [Grace near the end of her visit](guest-realism/2956-8370.jpg) left within a second of her 499.6 s plan. Her nature verdict suited the six species she saw. Anna Davis changed from taste_no_thrill to taste_thrill between ticks 2703 and 3031 as she reached the show and saw Allosaurus.

No sampled party spread more than 2 m from its leader in simulation. Anna Walker was the only subject recorded outside visitor cells, seven samples including (86,79) and (88,79) along a path edge. That looks like a follower cutting the verge, with no sustained shortcut. No subject took a park bus. Long walks alone cannot establish that a bus would have been faster. This sample says little about bus boarding or crowding across the park.

## Repeating the study

Use the [guest trace instructions](concepts/guests.md#following-individual-visits) on `a7c7075` with the logger and main hook from `4662851` for the original behavior. Game seed 12345, deterministic showcase. From the first 100 arrivals in number order, Python's `random.Random(21).choice` chose successively a family child, senior, lone adult, family leader and thrill-seeker, excluding parties already picked. I added the solo visitor among the first three room bookings. This favors early arrivals and long stays. Six visits cannot estimate how often these problems occur.

The [selected log rows](guest-realism/samples.tsv) include the tick and cell behind each finding. The trace samples every 45 ticks and at state changes. The counters distinguish passing needs and impulses from ordinary destination choices. The saved plan explains resumptions. A plan alone cannot tell us the result of a particular random roll. For the photos, the camera aims at the tracked guest's drawn position. The file names give the guest number and tick.

At Matt's request (December 15, 2026, 05:32 UTC), Codex@dellpc compared the same guests on the deterministic showcase at tick 6,600 with `--rowsum`. The gazebo wording left 329 guests and $1,050,707 unchanged. Replacing stale plans on direct trips, including hotel returns, changed those figures to 320 and $1,046,550 with identical animal rows. Check `audittest` for the stale restroom plan. Booking affordability and timing, interrupted safari queues and destination changes remain open for Matt.
