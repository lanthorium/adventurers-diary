// Run with Node and Playwright installed, with Chrome available on the test machine.
// CHROME_PATH can select another installed Chromium executable.
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const { chromium } = require("playwright");

async function main() {
    const helper = path.resolve(__dirname, "../Tools/OutingExport.html");
    await fs.access(helper);
    const dir = await fs.mkdtemp(path.join(os.tmpdir(), "diary-export-"));
    let browser;
    try {
        browser = await chromium.launch(process.env.CHROME_PATH
            ? { executablePath: process.env.CHROME_PATH } : { channel: "chrome" });
        const context = await browser.newContext({ viewport: { width: 900, height: 900 }, offline: true });
        const page = await context.newPage();
        const errors = [];
        page.on("pageerror", error => errors.push(error.message));
        await page.goto(pathToFileURL(helper).href);
        const outing = page.getByRole("textbox", { name: "Outing text" });
        const save = page.getByRole("button", { name: "Save outing" });
        const file = page.getByLabel("Choose a screenshot");
        const confirm = page.getByRole("checkbox");
        const entry = "Příliš žluťoučký kůň & 旅人\n</pre><script>window.injected = true</script>\n"
            + "Ještě jeden krok. ".repeat(1000);
        assert(await save.isDisabled());
        await outing.fill(entry);

        async function reopen(hasImage, expected = entry) {
            const ready = page.waitForEvent("download");
            await save.focus();
            await page.keyboard.press("Enter");
            const download = await ready;
            assert.equal(download.suggestedFilename(), "outing.html");
            const output = path.join(dir, "outing.html");
            await download.saveAs(output);
            const result = await context.newPage();
            await result.goto(pathToFileURL(output).href);
            assert.equal(await result.locator("pre").textContent(), expected);
            assert.equal(await result.locator("script").count(), 0);
            assert.equal(await result.locator("img").count(), hasImage ? 1 : 0);
            const source = await fs.readFile(output, "utf8");
            assert(!source.includes("private-filename"));
            if (hasImage) {
                assert.equal(await result.locator("img").evaluate(async img => {
                    await img.decode();
                    return img.naturalWidth;
                }), 120);
            }
            await result.close();
        }

        await reopen(false);
        const pixels = await page.evaluate(() => {
            const canvas = document.createElement("canvas");
            canvas.width = 120;
            canvas.height = 60;
            const ctx = canvas.getContext("2d");
            ctx.fillStyle = "#31594b";
            ctx.fillRect(0, 0, 120, 60);
            ctx.fillStyle = "#e0c47e";
            ctx.fillRect(15, 25, 90, 10);
            return canvas.toDataURL("image/png").split(",")[1];
        });
        const screenshot = path.join(dir, "private-filename.png");
        await fs.writeFile(screenshot, Buffer.from(pixels, "base64"));
        await file.setInputFiles(screenshot);
        await confirm.waitFor();
        assert(await save.isDisabled());
        await confirm.focus();
        await page.keyboard.press("Space");
        await reopen(true);
        assert.equal((await fs.readFile(screenshot)).toString("base64"), pixels);
        // Moving the source after preview must keep the bytes the player actually saw.
        await fs.rename(screenshot, path.join(dir, "moved.png"));
        await reopen(true);
        await outing.fill(entry + "!");
        assert(await save.isDisabled(), "confirm the pairing again after changing the text");
        await page.getByRole("button", { name: "Remove screenshot" }).click();
        await reopen(false, entry + "!");
        await file.setInputFiles({ name: "broken.jpg", mimeType: "image/jpeg", buffer: Buffer.from("incomplete") });
        await page.getByText("Choose a readable PNG or JPEG file.").waitFor();
        assert(await save.isDisabled());
        await page.getByRole("button", { name: "Remove screenshot" }).click();
        await reopen(false, entry + "!");
        assert.deepEqual(errors, []);
        console.log("Passed local export, image confirmation, original preservation and offline reopen.");
    } finally {
        if (browser) await browser.close();
        await fs.rm(dir, { recursive: true, force: true });
    }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
