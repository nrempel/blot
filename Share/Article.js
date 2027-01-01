// Safari runs this only when the share extension is invoked. Read a bounded
// sample of article prose, without following links or serializing the DOM.
var ExtensionPreprocessingJS = {
    run: function (args) {
        const result = {};
        try {
            const url = new URL(document.URL);
            if (url.protocol !== "https:" || url.username || url.password) return;
            result.address = url.href;
            const articles = document.querySelectorAll("article");

            const excluded = "form, input, textarea, select, button, nav, aside, footer, dialog, [contenteditable], [hidden], [aria-hidden=true], [role=textbox], [inert]";
            const visible = element => element.checkVisibility({opacityProperty: true, visibilityProperty: true});
            const readable = block => {
                if (block.closest(excluded) || block.querySelector(excluded) || !visible(block)) return false;
                // innerText can include transparent descendants. Omit the block
                // if it would mix visible prose with hidden or interactive text.
                const children = block.querySelectorAll("*");
                if (children.length > 256) return false;
                for (const child of children) {
                    if (!visible(child)) return false;
                }
                return true;
            };
            const selection = document.getSelection();
            if (selection && !selection.isCollapsed) {
                // A highlight never falls back to a page sample. Validate the
                // entire span, but return only the browser's selected words.
                if (selection.rangeCount !== 1 || articles.length > 1) return;
                const regions = articles.length ? articles : document.querySelectorAll("main");
                if (regions.length !== 1) return;
                const range = selection.getRangeAt(0);
                const prose = "p, h2, h3";
                const boundary = node => {
                    const element = node.nodeType === Node.TEXT_NODE ? node.parentElement : node;
                    return element.closest?.(prose);
                };
                const start = boundary(range.startContainer);
                const end = boundary(range.endContainer);
                if (!start || !end || !regions[0].contains(start)
                    || start.parentElement !== end.parentElement) return;

                const parts = [];
                let steps = 0;
                for (let node = start; node && ++steps <= 64; node = node.nextSibling) {
                    if (node.nodeType === Node.TEXT_NODE && !node.data.trim()) continue;
                    if (node.nodeType !== Node.ELEMENT_NODE || !node.matches(prose)
                        || !readable(node) || parts.length >= 16) return;
                    parts.push(node.innerText);
                    if (node !== end) continue;
                    const text = selection.toString().trim();
                    const normalize = value => value.replace(/\s+/g, " ");
                    if (text && text.length <= 8000
                        && normalize(parts.join(" ")).includes(normalize(text))) {
                        result.selection = text;
                    }
                    return;
                }
                return;
            }
            if (articles.length !== 1) return;
            const blocks = articles[0].querySelectorAll("p, h2, h3");
            let excerpt = "";
            for (let i = 0; i < Math.min(blocks.length, 128); i++) {
                const block = blocks[i];
                if (!readable(block)) continue;
                const text = block.innerText.trim();
                if (!text) continue;
                if (excerpt.length + text.length + 2 > 8000) break;
                excerpt += (excerpt ? "\n\n" : "") + text;
            }
            if (excerpt) result.excerpt = excerpt;
        } finally {
            args.completionFunction(result);
        }
    }
};
