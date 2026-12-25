extends UiKit.Plate
## Sector plate for the journal and the campaign briefing: the place, under the
## record's category and title.

const TINT := [Color("81deff"), Color("ffd481"), Color("ffac8c"), Color("dcafff")]
## Height of each view's subject, kept when a wide banner crops the plate.
const FOCUS := [0.62, 0.3, 0.4, 0.55]
var sector_id := -1
var category: Label
var headline: Label


func _init() -> void:
	super()
	custom_minimum_size.y = 120
	category = kicker
	headline = title


func show_record(map: int, small: String, large: String) -> void:
	if sector_id == map and headline.text == large and category.text == small:
		return
	sector_id = map
	focus.y = FOCUS[map]
	show_art(UiKit.sector_art(map), small, large, TINT[map])
	MenuMotion.fade_in(self, MenuMotion.PAGE_FADE, 0.0, MenuMotion.CARD_ALPHA)
