/*
 * SPDX-FileCopyrightText: © 2026 Tyler Nivin
 * SPDX-License-Identifier: MIT
 */

// @ts-check
import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";

// https://astro.build/config
export default defineConfig({
  site: "https://nivintw.github.io",
  base: "/nivintw-ai-plugins",
  integrations: [
    starlight({
      title: "nivintw-ai-plugins",
      description:
        "Tyler Nivin's AI coding agent plugins for Claude Code and Antigravity: castify, dev-kit, and worktree-guard.",
      favicon: "/favicon.svg",
      social: [
        {
          icon: "github",
          label: "GitHub",
          href: "https://github.com/nivintw/nivintw-ai-plugins",
        },
      ],
      editLink: {
        baseUrl:
          "https://github.com/nivintw/nivintw-ai-plugins/edit/main/docs/",
      },
      lastUpdated: true,
      customCss: ["./src/styles/custom.css"],
      sidebar: [
        { label: "Overview", link: "/" },
        { label: "castify", slug: "castify" },
        {
          label: "dev-kit",
          items: [
            { label: "Overview", slug: "dev-kit" },
            { label: "ship", slug: "dev-kit/ship" },
            { label: "land", slug: "dev-kit/land" },
            { label: "fleet-ship", slug: "dev-kit/fleet-ship" },
            { label: "review-pr", slug: "dev-kit/review-pr" },
            { label: "generate-docs", slug: "dev-kit/generate-docs" },
            {
              label: "handle-task-tracking",
              slug: "dev-kit/handle-task-tracking",
            },
            { label: "open-work", slug: "dev-kit/open-work" },
            { label: "cleanup-locally", slug: "dev-kit/cleanup-locally" },
            { label: "doctor", slug: "dev-kit/doctor" },
            {
              label: "pre-public-hardening",
              slug: "dev-kit/pre-public-hardening",
            },
            { label: "dry-dock-overhaul", slug: "dev-kit/dry-dock-overhaul" },
            {
              label: "template-reconcile",
              slug: "dev-kit/template-reconcile",
            },
          ],
        },
        { label: "worktree-guard", slug: "worktree-guard" },
      ],
    }),
  ],
});
