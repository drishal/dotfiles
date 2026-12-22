tern.css("notop", [[
/* Reclaim the reserved bands around the terminal in the clean layouts. */
html.lay-rail.tabs-v.tabs-auto {
	--tn-band: 0px;
	--vt-room: 0px;
	background: var(--tv-bg);
}
html.lay-rail.tabs-v.tabs-auto #panel { background: var(--tv-bg); }
html.lay-float {
	--tn-bar: 0px;
	--vt-room: 0px;
}
/* Vertical tabs live in the hover sidebar, not in a second strip above it. */
html.lay-float.tabs-v.tabs-auto.tn-vt-out #tabbar {
	transform: translateX(calc(0px - var(--vt-w)));
	opacity: 0;
	pointer-events: none;
}
html.lay-float.dense-compact :is(.tn-stage, .tp) {
	top: 0;
}

/* Replace the broad working glow with one quiet border on a lone pane.
   It disappears while the pointer is elsewhere and remains on keyboard focus. */
.tn-stage .tn-pane.lone:not(.pip, .glimpse) { border-radius: 12px; }
.tn-stage .tn-pane.lone:not(.pip, .glimpse) > .tn-body {
	border-radius: inherit;
	box-shadow: inset 0 0 0 1px transparent;
	transition: box-shadow 0.18s var(--out);
}
.tn-stage .tn-pane.lone:not(.pip, .glimpse):is(:hover, :focus-within) > .tn-body {
	box-shadow:
		inset 0 0 0 1px var(--l2),
		0 12px 30px -18px rgba(0, 0, 0, 0.65);
}
.tn-stage .tn-pane.lone:not(.pip, .glimpse) :is(.tn-glow, .tn-zoomring) {
	display: none;
}

/* The centered 24 px pill is the hidden pane header's drag grip. */
.tn-stage .tn-pane.lone:not(.pip, .glimpse) :is(.tn-grip, .tn-hb) {
	display: none;
}
]])
