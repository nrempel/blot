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
            if (articles.length !== 1) return;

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
                // Never widen an explicit selection to the full article. Keep
                // only a passage within one visible paragraph or heading.
                if (selection.rangeCount !== 1) return;
                const range = selection.getRangeAt(0);
                const root = range.commonAncestorContainer;
                const element = root.nodeType === Node.TEXT_NODE ? root.parentElement : root;
                const block = element.closest("p, h2, h3");
                if (!block || !articles[0].contains(block) || !readable(block)) return;
                const text = selection.toString().trim();
                if (text && text.length <= 8000 && block.innerText.includes(text)) {
                    result.selection = text;
                }
                return;
            }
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
