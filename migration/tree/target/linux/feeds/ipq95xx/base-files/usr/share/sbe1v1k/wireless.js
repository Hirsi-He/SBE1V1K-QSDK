'require view';

// The stock wireless page is replaced by the SBE1V1K WiFi settings page
// (multi-band unify / MLO / per-band config + deduped station list).
// Keeping the same menu entry ("Wireless") avoids a second config menu.
return view.extend({
	render: function() {
		window.location.replace('/cgi-bin/luci/admin/network/sbe1v1k');
		return E([]);
	}
});