extends GutTest
## The pause Controls screen reuses the onboarding card as a read-only reference.

const PAGE: PackedScene = preload("res://ui/menus/controls_page.tscn")


func test_controls_page_shows_card_and_a_back_button() -> void:
	var page: MenuScreen = PAGE.instantiate() as MenuScreen
	add_child_autofree(page)
	assert_eq(page.title_text(), "CONTROLS")

	var card: ControlsCard = page.get_node_or_null("Centre/ControlsCard") as ControlsCard
	assert_not_null(card, "card is instanced inside the menu")
	if card != null:
		assert_gt(card.row_count(), 0)
		assert_false(card.dismiss_on_confirm, "pause page uses Back, not confirm")
		assert_false(card.persist_on_dismiss)

	var buttons: Array[String] = []
	for button: Button in page.buttons():
		buttons.append(button.text.to_lower())
	assert_true(buttons.has("back"))
	assert_eq(page.first_button().text.to_lower(), "back")


func test_pause_menu_offers_controls() -> void:
	var pause: MenuScreen = preload("res://ui/menus/pause.tscn").instantiate() as MenuScreen
	add_child_autofree(pause)
	var labels: Array[String] = []
	for button: Button in pause.buttons():
		labels.append(button.text.to_lower())
	assert_true(labels.has("controls"))
