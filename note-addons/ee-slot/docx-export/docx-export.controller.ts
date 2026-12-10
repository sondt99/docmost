import {
  Body,
  Controller,
  HttpCode,
  HttpStatus,
  Inject,
  NotFoundException,
  Post,
  Res,
  UseGuards,
} from '@nestjs/common';
import { IsNotEmpty, IsString } from 'class-validator';
import { FastifyReply } from 'fastify';
import { pageNodeToDocxBuffer } from '@docmost/editor-ext';
import { Page, User } from '@docmost/db/types/entity.types';
import { PageRepo } from '@docmost/db/repos/page/page.repo';
import { AttachmentRepo } from '@docmost/db/repos/attachment/attachment.repo';
import { JwtAuthGuard } from '../../common/guards/jwt-auth.guard';
import { AuthUser } from '../../common/decorators/auth-user.decorator';
import { ApiKeyScope } from '../../common/decorators/api-key-scope.decorator';
import { getPageTitle, sanitizeFileName } from '../../common/helpers';
import { getProsemirrorContent } from '../../common/helpers/prosemirror/utils';
import { jsonToNode } from '../../collaboration/collaboration.util';
import { PageAccessService } from '../../core/page/page-access/page-access.service';
import { StorageService } from '../../integrations/storage/storage.service';
import { AuditEvent, AuditResource } from '../../common/events/audit-events';
import {
  AUDIT_SERVICE,
  IAuditService,
} from '../../integrations/audit/audit.service';
import { attachmentIdFromSrc } from './attachment-id';

const DOCX_MIME =
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

export class DocxExportDto {
  @IsString()
  @IsNotEmpty()
  pageId: string;
}

// POST /api/docx-export is the endpoint the export modal calls when Word is
// picked. The conversion itself is upstream's open ProseMirror-to-DOCX
// serializer in @docmost/editor-ext; this controller only does the same access
// checks as pages/export and hands the serializer the page and its images.
@Controller()
export class DocxExportController {
  constructor(
    private readonly pageRepo: PageRepo,
    private readonly attachmentRepo: AttachmentRepo,
    private readonly pageAccessService: PageAccessService,
    private readonly storageService: StorageService,
    @Inject(AUDIT_SERVICE) private readonly auditService: IAuditService,
  ) {}

  @ApiKeyScope('read')
  @UseGuards(JwtAuthGuard)
  @HttpCode(HttpStatus.OK)
  @Post('docx-export')
  async exportPage(
    @Body() dto: DocxExportDto,
    @AuthUser() user: User,
    @Res() res: FastifyReply,
  ) {
    const page = await this.pageRepo.findById(dto.pageId, {
      includeContent: true,
    });

    if (!page || page.deletedAt) {
      throw new NotFoundException('Page not found');
    }

    await this.pageAccessService.validateCanView(page, user);
    await this.pageAccessService.validateCanExport(
      page.spaceId,
      page.workspaceId,
    );

    // Same shape as the HTML and Markdown export: the title becomes the first
    // heading. Copy the content array so the page object is left untouched.
    const stored = getProsemirrorContent(page.content);
    const content = [...(stored.content ?? [])];
    if (page.title) {
      content.unshift({
        type: 'heading',
        attrs: { level: 1 },
        content: [{ type: 'text', text: getPageTitle(page.title) }],
      });
    }

    const buffer = await pageNodeToDocxBuffer(
      jsonToNode({ ...stored, content }),
      (src) => this.readImage(src, page, user),
    );

    this.auditService.log({
      event: AuditEvent.PAGE_EXPORTED,
      resourceType: AuditResource.PAGE,
      resourceId: page.id,
      spaceId: page.spaceId,
      metadata: {
        title: getPageTitle(page.title),
        format: 'docx',
        spaceId: page.spaceId,
      },
    });

    const fileName =
      sanitizeFileName(page.title || 'untitled', { preserveSpaces: true }) +
      '.docx';

    res.headers({
      'Content-Type': DOCX_MIME,
      'Content-Disposition':
        'attachment; filename="' + encodeURIComponent(fileName) + '"',
    });

    res.send(buffer);
  }

  // The serializer calls this for every image and diagram. A throw makes it
  // leave that one picture out, which is what we want for anything that is not
  // a stored file of this space the user may see. Nothing is ever fetched from
  // a URL, so an image linked from another site is skipped, not requested.
  private async readImage(
    src: string,
    page: Page,
    user: User,
  ): Promise<Uint8Array> {
    const attachmentId = attachmentIdFromSrc(src);
    if (!attachmentId) {
      throw new Error('Not a stored attachment');
    }

    const attachment = await this.attachmentRepo.findById(attachmentId);
    if (
      !attachment ||
      attachment.deletedAt ||
      attachment.workspaceId !== page.workspaceId ||
      attachment.spaceId !== page.spaceId
    ) {
      throw new Error('Attachment not found');
    }

    // A picture pasted from another page still belongs to that page.
    if (attachment.pageId && attachment.pageId !== page.id) {
      const owner = await this.pageRepo.findById(attachment.pageId);
      if (!owner || owner.deletedAt) {
        throw new Error('Attachment not found');
      }
      await this.pageAccessService.validateCanView(owner, user);
    }

    return this.storageService.read(attachment.filePath);
  }
}
