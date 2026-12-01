# Get Hopboard found on Google

**Start with Search Console after the website is live.** Add or select the portfolio property, submit the sitemap, and request indexing for the Hopboard page. You can do this with your Google account and a browser.

[Open the Hopboard website](https://azrinfreeman.github.io/hopboard/) · [Open Search Console](https://search.google.com/search-console/)

## 1. What changed and why

Your public GitHub repository gives people a place to read the code and download releases. The new website gives them a short explanation of what Hopboard does, how to use it, and which version to download. Google can discover the website through links and sitemaps. We do not have a prior Search Console report for the GitHub repository, so we cannot tell why it was absent from your search results.

![How Google discovers, crawls, and may index Hopboard](../diagrams/how-google-finds-projects.svg)

**Crawling** is when Google visits a URL and reads it. **Indexing** is when Google decides to store the page in its search index. **Ranking** is how Google orders matching results for a particular search. A public page can be crawled without being indexed, and an indexed page can rank below other results.

**AI Overview** is an optional generated answer in some Google searches. Use URL Inspection to check indexing. An AI Overview about Hopboard can be incomplete even if the website is indexed. [Google's crawling and indexing FAQ](https://developers.google.com/search/help/crawling-index-faq)

![Live Hopboard page with the name, product description and release links marked](../diagrams/landing-page-preview.png)

*On the published page, 1 identifies the project, 2 explains what it does, and 3 takes visitors to the downloads. All three are in the HTML that GitHub Pages serves.*

## 2. How the two repositories publish it

![The portfolio and GitHub repository link to the landing page, and Search Console takes the sitemap URL](../diagrams/seo-ecosystem-map.svg)

1. In the Hopboard repository, I added `site/index.html` and `site/styles.css`. The text and links live in the HTML. The CSS controls the layout, colors and light or dark appearance. The page reuses the illustrated artwork and trailer already in `docs/media/`.
2. I added a descriptive page title and summary, a **canonical URL** (the address we want Google to choose), and Open Graph metadata (the text and image a shared link can display). **JSON-LD** is structured data embedded in the HTML. The software entry describes Hopboard and its download without inventing ratings.
3. I added `site/sitemap.xml` with the Hopboard URL. A **sitemap** is a list of URLs for search engines to discover. In GitHub, I selected **Settings → Pages → Source → GitHub Actions** through the repository API. The workflow in `.github/workflows/pages.yml` packages the site and selected media and publishes them on **GitHub Pages**, GitHub's static website hosting service.
4. I updated the opening of Hopboard's `README.md` and the repository's **About** settings to describe the app and link to the site. I added discovery topics and kept the existing portfolio topics.
5. In the portfolio repository, I added a canonical URL and a fallback Hopboard link in `index.html`. The usual interactive portfolio picks up the link from the Hopboard entry in `src/data/overrides.ts`.
6. I added `public/sitemap.xml` and `public/robots.txt` to the portfolio. **robots.txt** tells crawlers where they may go and advertises both sitemaps. Its effective location is the shared hostname root, so the portfolio publishes it at `/robots.txt`. Both repositories were pushed to `main`. The portfolio used a separate checkout to leave the review branch alone.

[GitHub Pages publishing sources](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site) · [Google's sitemap guide](https://developers.google.com/search/docs/crawling-indexing/sitemaps/build-sitemap)

## 3. Verify ownership and ask Google to crawl

1. Open [Google Search Console](https://search.google.com/search-console/) and sign in. Open the property picker in the upper-left. Select `https://azrinfreeman.github.io/` if it already appears and you have access. That URL-prefix property covers the portfolio and the Hopboard folder.
2. If it is missing, choose **Add property → URL prefix**, enter `https://azrinfreeman.github.io/`, and click **Continue**. Use **HTML file** verification. Download the file Google gives your account. If the filename and contents match the verification file already in the portfolio's `public/` folder, use the existing file. Otherwise add your downloaded file to that folder with its original filename and commit and push it to the portfolio's `main` branch.
3. Wait for the portfolio workflow under **Actions** to finish. Click the verification file URL shown by Google and check that it opens on the site. Return to Search Console and click **Verify**. Keep the file deployed.
4. In the left menu choose **Sitemaps**. Under **Add a new sitemap**, enter `sitemap.xml` and click **Submit**. Do the same with `hopboard/sitemap.xml`. If the field shows no URL prefix, paste the full sitemap address. Under **Submitted sitemaps**, look for **Success** after Google fetches each file. Either sitemap lists the landing page, so one successful submission already covers it.
5. Paste `https://azrinfreeman.github.io/hopboard/` in the **Inspect any URL** bar at the top and press Enter. Click **Test live URL**. If the live test shows that the page is available to Google, click **Request indexing**. An owner or full user can request indexing.
6. Open the same inspection again later to see Google's stored status. The live test checks the page now. The stored report reflects Google's previous crawl or indexing decision. A request queues the page for consideration.

**If verification fails**, make sure you selected the root URL-prefix property and that the exact verification URL loads without signing in. **If a sitemap cannot be fetched**, open it in a private browser window and check that it shows XML. Use the published addresses [portfolio sitemap](https://azrinfreeman.github.io/sitemap.xml) and [Hopboard sitemap](https://azrinfreeman.github.io/hopboard/sitemap.xml).

[Google ownership verification](https://support.google.com/webmasters/answer/9008080) · [URL Inspection](https://support.google.com/webmasters/answer/12482179) · [Request a crawl](https://developers.google.com/search/docs/crawling-indexing/ask-google-to-recrawl)

## 4. Track and troubleshoot

![Day 1, week 1, week 4 and week 8 are review points for tracking indexing](../diagrams/indexing-timeline.svg)

The dates above are reminders you can put on your calendar. Google sets its own schedule and may take days or weeks to crawl and decide whether to index.

| Search Console status | What to do |
| --- | --- |
| URL is on Google | The page is indexed. Open **Performance** to see impressions as data becomes available. |
| Discovered, currently not indexed | Google knows the address. Check the sitemap and live URL, then allow time for crawling. |
| Crawled, currently not indexed | Check the live page, canonical choice, and whether the content answers what visitors need. Improve anything missing and request a crawl after a meaningful change. |
| Duplicate or alternate page | Review **Google-selected canonical** in URL Inspection. Keep your links and sitemaps pointing to the same HTTPS address with its trailing slash. |
| Blocked, excluded by noindex, or 404 | Check the exact URL and the live test. Confirm the Pages workflow succeeded and that the host's robots rules and the HTML allow indexing. |

Try searching in a private window for `"hopboard" "clipboard"`, `site:azrinfreeman.github.io/hopboard/`, and `"hopboard" "Azrinfreeman"`. A `site:` query can omit pages, so use Search Console as your primary status check. Once the page gets impressions, open **Performance**, apply a **Page** filter for the landing URL, and review **Queries** to see what people typed.

**Bing.** After the Google property is verified, open [Bing Webmaster Tools](https://www.bing.com/webmasters/), choose **Add a site → Import from Google Search Console**, approve access, select your verified property, and click **Import**. Check its **Sitemaps** report after import. [Bing's site verification instructions](https://www2.bing.com/webmasters/help/add-and-verify-site-12184f8b)

## 5. Help people discover Hopboard

A **backlink** is a link from another page to yours. Share the project where the audience has a reason to try it. Use the landing page for visitors and the repository link when people need the source or want to report a bug.

**Reusable copy.** Title: “Hopboard — Local Wi-Fi Clipboard for Windows and Android.” Description: “Copy text, images, and files between Windows PCs on the same Wi-Fi, or share text with Android. Hopboard is open source and works without a cloud account.” Suggested tags: clipboard, Windows, Android, local network, open source.

### GitHub profile and share image

1. Open your [GitHub profile](https://github.com/Azrinfreeman). Choose **Customize your pins**, select **hopboard**, and save.
2. In the Hopboard repository, open **Settings → General → Social preview → Edit → Upload an image**. Choose `docs/diagrams/hopboard-social-preview.jpg` (1280 × 640). Copy the repo URL into a draft post to check the preview. [GitHub social preview instructions](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/customizing-your-repositorys-social-media-preview)

### Publishing options

| Where | How to start |
| --- | --- |
| [YouTube Studio](https://studio.youtube.com/) | Choose **Create → Upload videos**. Select `docs/media/Hopboard-Trailer.mp4`, paste the title and description, add the landing URL on its own line, complete the audience prompts, and choose visibility. Open the published description to test the link. |
| [AlternativeTo](https://alternativeto.net/) | Sign in, search for an existing Hopboard listing, and use **Add new application** if needed. Enter the site, Windows and Android, license, and a description. Clearly mark Android as a preview. Submit for review. |
| [itch.io](https://itch.io/dashboard) | Create a project, set its type to a downloadable tool, describe it, mark Windows and Android, and use the official release as the download source or upload the matching binaries. Preview the draft before making it public. |
| [WinGet](https://learn.microsoft.com/en-us/windows/package-manager/package/manifest) | Use `wingetcreate new` with the exact Windows release asset URL. Fill in publisher, package ID, version and installer details. Validate the manifest with `winget validate` and test a local install before submitting to `microsoft/winget-pkgs`. |
| [IzzyOnDroid](https://codeberg.org/IzzyOnDroid/repodata) | Review its inclusion criteria, search for an existing request, and follow its submission template. Include the source, signed APK link, supported architecture, and version. |
| [DEV](https://dev.to/new) | Write a short build story, add a clipboard example and the link, then preview and publish. |
| [Show HN](https://news.ycombinator.com/showhn.html) | Read the Show HN rules. If it fits, submit “Show HN: Hopboard, a local Wi-Fi clipboard” with a usable download and a comment explaining the Windows and Android workflows. |
| [Reddit](https://www.reddit.com/) | Find a relevant community, check its self-promotion rules, then post a short demo with your affiliation and the link if allowed. |
| [LinkedIn](https://www.linkedin.com/) | Start a post, describe the workflow that motivated the app, include the trailer or an image, add the URL, and check the preview before publishing. |

## 6. Maintain the site after a release

1. In Hopboard, publish the new release and confirm its Windows and Android asset filenames under **Releases**. Open `site/index.html`. Change both download links, the visible version, the release-notes link, and the JSON-LD version and download URL together.
2. Update the README's version label. If platform support changes, update the website, README, and repository About description to agree. Keep the APK preview label while it applies.
3. Commit and push to `main`. In GitHub **Actions**, open **Deploy Hopboard to GitHub Pages** and check that both jobs passed. Open the website in a private window and test the links. If you change only the README, the site workflow does not rerun.
4. If you move to a custom domain, follow GitHub's DNS and HTTPS setup first. Verify the new Search Console property, update the canonical, Open Graph, JSON-LD, sitemap and links in both repositories, and submit the new sitemap. Keep the old URL redirecting to the equivalent page and check that it works. [GitHub Pages custom domains](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/about-custom-domains-and-github-pages)

### Reuse this 15-minute checklist

Once the site exists, use this checklist for any project you publish.

- [ ] Open the public page in a private window. Check the project name, platforms, download links and setup.
- [ ] Check the preferred page URL, the host's robots.txt, and the sitemap.
- [ ] Link the site from the repository About section, README and your portfolio.
- [ ] Verify the site in Search Console. Submit the sitemap and run URL Inspection.
- [ ] Record the status and pick a date to check again. Test the page once more after the next release.
