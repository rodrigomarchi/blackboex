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
    await expect(
      this.page.getByRole('heading', { name: 'New Project' }),
    ).toBeVisible();
    await this.page.getByLabel('Name').fill(name);
    await this.page.getByRole('button', { name: 'Create' }).click();
    await expect(this.page).toHaveURL(
      /\/orgs\/[^/]+\/projects\/[^/]+\/settings\/general$/,
    );

    const slug = this.currentProjectSlug();
    await expect(this.page.getByLabel('Project Name')).toHaveValue(name);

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
