import { expect, Page } from '@playwright/test';
import { SeededProject, SeededWorkspace } from '../helpers/workspace';

export class ProjectPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  projectsPath(workspace: SeededWorkspace) {
    return `/orgs/${workspace.org.slug}/projects`;
  }

  projectRootPath(workspace: SeededWorkspace, project: Pick<SeededProject, 'slug'>) {
    return `/orgs/${workspace.org.slug}/projects/${project.slug}`;
  }

  projectSettingsPath(
    workspace: SeededWorkspace,
    project: Pick<SeededProject, 'slug'>,
  ) {
    return `${this.projectRootPath(workspace, project)}/settings/general`;
  }

  async openProjectsIndex(workspace: SeededWorkspace) {
    await this.page.goto(this.projectsPath(workspace));
    await expect(
      this.page.getByRole('heading', { name: 'Projects', exact: true }),
    ).toBeVisible();
  }

  async createProject(workspace: SeededWorkspace, name: string) {
    await this.page.goto(`${this.projectsPath(workspace)}/new`);
    await this.page.locator('#start-form input[name="name"]').fill(name);
    await this.page.locator('#start-form button[type="submit"]').click();
    await expect(this.page).toHaveURL(
      /\/orgs\/[^/]+\/projects\/(?!new)[^/]+$/,
    );

    const slug = this.currentProjectSlug();
    await expect(this.page.getByText(name).first()).toBeVisible();

    return {
      key: null,
      id: '',
      name,
      slug,
      description: null,
      pages: [],
      playgrounds: [],
      flows: [],
      envVars: [],
    } satisfies SeededProject;
  }

  currentProjectSlug() {
    const match = this.page.url().match(/\/projects\/([^/?#]+)/);
    if (!match) throw new Error(`Could not find project slug in ${this.page.url()}`);
    return match[1];
  }
}
