import { useId } from 'react';
import { Button } from '@/components/ui/base/buttons/button';
import { Dialog, Modal, ModalOverlay } from '@/components/ui/application/modals/modal';

export function ConfirmDialog({
  isOpen,
  title,
  description,
  children,
  confirmLabel = 'Confirm',
  cancelLabel = 'Cancel',
  confirmColor = 'primary',
  onConfirm,
  onCancel,
}) {
  const titleId = useId();
  if (!isOpen) return null;

  return (
    <ModalOverlay isOpen={isOpen} onOpenChange={(open) => !open && onCancel?.()} isDismissable>
      <Modal className="w-full max-w-md">
        <Dialog className="p-6 outline-hidden" aria-labelledby={titleId}>
          <h3 id={titleId} className="text-lg font-semibold text-primary font-display">{title}</h3>
          {description ? <p className="mt-2 text-sm text-tertiary">{description}</p> : null}
          {children}
          <div className="mt-6 flex justify-end gap-3">
            <Button color="secondary" size="md" onPress={onCancel}>
              {cancelLabel}
            </Button>
            <Button color={confirmColor} size="md" onPress={onConfirm}>
              {confirmLabel}
            </Button>
          </div>
        </Dialog>
      </Modal>
    </ModalOverlay>
  );
}
